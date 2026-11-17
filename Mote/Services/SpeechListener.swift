import AVFoundation
import Foundation
import Speech

/// On-device speech recognition (iOS 26 `SpeechAnalyzer` + `DictationTranscriber`).
/// Audio never leaves the phone; only the resulting text is sent to the server.
///
/// Adapted from Relay's `SpeechDictationController`. If a third GSV app needs
/// this, it belongs in gsv-ios-kit rather than a third copy.
@MainActor
final class SpeechListener {
    enum Failure: LocalizedError, Equatable {
        case permissionDenied
        case localeNotSupported
        case assetUnavailable
        case audioSetupFailed(String)

        var errorDescription: String? {
            switch self {
            case .permissionDenied: "Microphone or speech recognition permission is off."
            case .localeNotSupported: "On-device speech recognition isn't available for this language."
            case .assetUnavailable: "The on-device speech model couldn't be downloaded."
            case .audioSetupFailed(let detail): detail
            }
        }
    }

    /// Keep the microphone running between turns instead of opening it for
    /// each one. Set while the person is sharing their screen: the app is in
    /// the background then, where iOS suspends anything that lets go of audio
    /// and refuses to let it start again.
    var staysOpen = false

    private(set) var isListening = false
    private(set) var text = ""

    /// Called on the main actor whenever the transcript changes while listening.
    var onTextChange: ((String) -> Void)?
    /// Called on the main actor with the microphone loudness (0...1) while listening.
    var onLevel: ((Double) -> Void)?
    /// Called when the microphone was taken away while it was being held open
    /// and couldn't be reopened here. The conversation has to start over.
    var onMicrophoneLost: (() -> Void)?

    private let gate = ListeningGate()
    private var transcriber: DictationTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var reservedLocale: Locale?
    private var finalizedText = ""
    private var volatileText = ""

    /// The microphone is `VoiceIO`'s, shared with Mote's voice so its echo
    /// can be cancelled. This only decides where its sound goes.
    init() {
        let gate = gate
        // A rebuilt engine has a new microphone format; the converter must start over.
        VoiceIO.shared.whenRebuilt { [weak self] in
            if let sink = gate.sink {
                gate.sink = .init(builder: sink.builder, format: sink.format, converter: AudioBufferConverter())
            }
            // It restarts itself if it was running; if it couldn't, whoever holds it open has to start over.
            if let self, self.staysOpen, !VoiceIO.shared.isRunning { self.onMicrophoneLost?() }
        }
    }

    /// Starts listening. Throws `Failure` (or an audio error) if it can't.
    func start() async throws {
        guard !isListening else { return }
        // Always rebuild: an analyzer that failed once tends to refuse a restart.
        await teardown()
        do {
            try await prepare()
        } catch {
            await teardown()
            throw error
        }
        gate.isOpen = true
        isListening = true
    }

    /// Stops listening and returns everything heard.
    @discardableResult
    func stop() async -> String {
        let wasListening = isListening
        gate.isOpen = false
        isListening = false

        if wasListening {
            try? await analyzer?.finalize(through: nil)
            try? await Task.sleep(for: .milliseconds(80))
        }
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        await teardown()
        return result
    }

    /// Stops listening and throws away whatever was heard.
    func cancel() async {
        await teardown()
    }

    private func teardown() async {
        gate.isOpen = false
        isListening = false

        // Nothing reaches the recognizer from here on, whether or not the microphone keeps running.
        gate.sink = nil
        if !staysOpen { VoiceIO.shared.release() }
        inputBuilder?.finish()
        inputBuilder = nil

        await analyzer?.cancelAndFinishNow()
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil

        if let reservedLocale {
            _ = await AssetInventory.release(reservedLocale: reservedLocale)
            self.reservedLocale = nil
        }
        finalizedText = ""
        volatileText = ""
        text = ""
    }

    private func prepare() async throws {
        guard await Self.requestSpeechPermission(), await Self.requestMicPermission() else {
            throw Failure.permissionDenied
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Failure.localeNotSupported
        }

        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
        self.transcriber = transcriber

        try await ensureModelInstalled(for: transcriber, locale: locale)
        if try await AssetInventory.reserve(locale: locale) {
            reservedLocale = locale
        }

        let modules: [any SpeechModule] = [transcriber]
        let analyzer = SpeechAnalyzer(modules: modules)
        self.analyzer = analyzer

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules) else {
            throw Failure.audioSetupFailed("No compatible on-device speech audio format.")
        }
        try await analyzer.prepareToAnalyze(in: format)


        let (sequence, builder) = AsyncStream<AnalyzerInput>.makeStream()
        inputBuilder = builder

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    let piece = String(result.text.characters)
                    if result.isFinal {
                        self.finalizedText += piece
                        self.volatileText = ""
                    } else {
                        self.volatileText = piece
                    }
                    self.text = self.finalizedText + self.volatileText
                    self.onTextChange?(self.text)
                }
            } catch {
                // The stream ends when the analyzer is torn down.
            }
        }

        try await analyzer.start(inputSequence: sequence)
        // A microphone left running from the last turn only needs pointing at the new recognizer.
        gate.sink = .init(builder: builder, format: format, converter: AudioBufferConverter())
        claimMicrophone()
        do {
            try VoiceIO.shared.start()
        } catch {
            throw Failure.audioSetupFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Points the microphone at this listener. Claimed on every start: a
    /// live call (`RealtimeCall`) takes it in between.
    private func claimMicrophone() {
        let gate = gate
        VoiceIO.shared.microphone.listen { [weak self] buffer in
            guard let sink = gate.current() else { return }
            let level = AudioLevel.level(of: buffer)
            Task { @MainActor in self?.onLevel?(level) }
            guard let converted = try? sink.converter.convert(buffer, to: sink.format) else { return }
            sink.builder.yield(AnalyzerInput(buffer: converted))
        }
    }

    private func ensureModelInstalled(for transcriber: DictationTranscriber, locale: Locale) async throws {
        let wanted = locale.identifier(.bcp47)
        let installed = await Set(DictationTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        if installed.contains(wanted) { return }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let nowInstalled = await Set(DictationTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        if !nowInstalled.contains(wanted) { throw Failure.assetUnavailable }
    }

    private static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private static func requestMicPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { allowed in
                continuation.resume(returning: allowed)
            }
        }
    }
}

/// What the microphone tap reads on the audio thread: whether anyone is
/// listening, and where to send what it hears.
private final class ListeningGate: @unchecked Sendable {
    struct Sink {
        let builder: AsyncStream<AnalyzerInput>.Continuation
        let format: AVAudioFormat
        /// Only ever used from the audio thread.
        let converter: AudioBufferConverter
    }

    private let lock = NSLock()
    private var open = false
    private var destination: Sink?

    var isOpen: Bool {
        get { lock.withLock { open } }
        set { lock.withLock { open = newValue } }
    }

    var sink: Sink? {
        get { lock.withLock { destination } }
        set { lock.withLock { destination = newValue } }
    }

    /// The place to send sound right now, or nil if it should be dropped.
    func current() -> Sink? {
        lock.withLock { open ? destination : nil }
    }
}
