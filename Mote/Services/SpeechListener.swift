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

    private let audioEngine = AVAudioEngine()
    private let gate = ListeningGate()
    private var transcriber: DictationTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var reservedLocale: Locale?
    private var tapInstalled = false
    private var finalizedText = ""
    private var volatileText = ""

    init() {
        // Headphones connecting, a call ending: the microphone's format can
        // change under a tap that was installed for the old one. Take the tap
        // out, so the next turn installs one that matches.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: audioEngine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.microphoneChanged() }
        }
    }

    private func microphoneChanged() {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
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
        if !staysOpen { closeMicrophone() }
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

    /// Stops the microphone itself. In the usual turn-by-turn use this happens
    /// after every turn; with `staysOpen`, only when that ends.
    func closeMicrophone() {
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        guard !AudioRoute.isContinuous else { return }
        // Deactivate so iOS clears the orange microphone indicator.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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

        do {
            if staysOpen {
                try AudioRoute.enterContinuous()
            } else {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
                try session.setActive(true)
            }
        } catch {
            throw Failure.audioSetupFailed("Audio session failed: \(error.localizedDescription)")
        }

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
        if !tapInstalled { try installMicrophoneTap() }
        gate.sink = .init(builder: builder, format: format, converter: AudioBufferConverter())

        if !audioEngine.isRunning {
            do {
                audioEngine.prepare()
                try audioEngine.start()
            } catch {
                throw Failure.audioSetupFailed("Microphone failed to start: \(error.localizedDescription)")
            }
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

    private func installMicrophoneTap() throws {
        let gate = gate
        let input = audioEngine.inputNode
        let micFormat = input.outputFormat(forBus: 0)

        guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else {
            throw Failure.audioSetupFailed("The microphone isn't ready yet.")
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { [weak self] buffer, _ in
            // Where the sound goes is looked up each time, so the same tap can
            // feed one turn's recognizer after another, or nothing in between.
            guard let sink = gate.current() else { return }
            let level = AudioLevel.level(of: buffer)
            Task { @MainActor in self?.onLevel?(level) }
            guard let converted = try? sink.converter.convert(buffer, to: sink.format) else { return }
            sink.builder.yield(AnalyzerInput(buffer: converted))
        }
        tapInstalled = true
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
