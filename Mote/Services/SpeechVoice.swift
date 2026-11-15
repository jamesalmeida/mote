import AVFoundation
import os

/// Speaks Mote's replies.
///
/// The voice is a neural one synthesized on the server and streamed back, so
/// it sounds like a person. If that can't be reached (offline, the service is
/// down) or the person chose the built-in voice, the phone's own synthesizer
/// says the words instead: flatter, but it always works.
///
/// Replies arrive a sentence at a time, so speech is a queue: `enqueue` each
/// chunk as it is ready, then `finish()` to wait until the last one is spoken.
/// Audio for a queued sentence is fetched while the one before it plays.
@MainActor
final class SpeechVoice {
    /// Whether to use the server's voice for the next reply. Read per reply,
    /// so changing the voice setting takes effect on the next thing said.
    var usesNeuralVoice: () -> Bool = { true }
    /// Output loudness (0...1) while the neural voice is playing.
    var onLevel: ((Double) -> Void)? {
        didSet {
            player.onLevel = { [weak self] level in
                guard let self else { return }
                self.loudest = max(self.loudest, level)
                self.onLevel?(level)
            }
        }
    }
    /// Called once per reply, at the moment sound actually starts. Until then
    /// Mote is still fetching its voice, which is not yet speaking.
    var onSound: (() -> Void)?
    /// True while the phone's own voice is covering for the server's.
    private(set) var fellBack = false

    /// How the most recent reply was spoken, for Safe Mode.
    struct Summary: Equatable {
        /// The server's voice was asked for.
        var natural = false
        /// Why the phone's voice took over, if it did.
        var problem: String?
        /// From the first sentence being ready to the first sound.
        var soundAfter: Duration?
    }
    private(set) var summary: Summary?

    private struct Sentence {
        let text: String
        /// Already being fetched; nil when this reply uses the phone's voice.
        let audio: AsyncThrowingStream<Data, Error>?
    }

    private let backend = MoteBackend()
    private let player = StreamedAudioPlayer(sampleRate: MoteBackend.speechSampleRate)
    private let system = SystemVoice()
    private var feed: AsyncStream<Sentence>.Continuation?
    private var pump: Task<Void, Never>?
    private var neural = true
    private var sessionActive = false
    private var soundStarted = false
    private var began = ContinuousClock.now
    private var loudest = 0.0
    private let log = Logger(subsystem: "com.gsv.mote", category: "voice")

    /// Adds `text` to what is being said. Starts speaking at once if idle.
    func enqueue(_ text: String) {
        if pump == nil { begin() }
        let wantsAudio = neural && !fellBack
        feed?.yield(Sentence(text: text, audio: wantsAudio ? backend.speech(text) : nil))
    }

    /// Returns when everything enqueued has been spoken, or speech was stopped.
    func finish() async {
        guard let pump else { return }
        feed?.finish()
        await pump.value
        // Unless something else has started speaking in the meantime.
        if self.pump == pump { end() }
    }

    /// Speaks one whole piece of text and returns when done.
    func speak(_ text: String) async {
        stop()
        enqueue(text)
        await finish()
    }

    /// Cuts speech off mid-word and drops anything queued.
    func stop() {
        pump?.cancel()
        feed?.finish()
        player.stop()
        system.stop()
        end()
    }

    private func begin() {
        neural = usesNeuralVoice()
        fellBack = false
        began = .now
        loudest = 0
        soundStarted = false
        summary = Summary(natural: neural)
        activateSession()
        let (sentences, feed) = AsyncStream<Sentence>.makeStream()
        self.feed = feed
        pump = Task { [weak self] in
            for await sentence in sentences {
                guard let self, !Task.isCancelled else { return }
                await self.say(sentence)
            }
            await self?.player.drain()
            if let self, !Task.isCancelled {
                log.debug("spoke for \(ContinuousClock.now - self.began, privacy: .public), peak level \(self.loudest, privacy: .public)")
            }
        }
    }

    private func end() {
        pump = nil
        feed = nil
        player.stop()
        deactivateSession()
    }

    private func say(_ sentence: Sentence) async {
        guard let audio = sentence.audio, !fellBack else {
            await player.drain()
            guard !Task.isCancelled else { return }
            noteSound()
            await system.speak(sentence.text)
            return
        }
        var heardAny = false
        do {
            for try await piece in audio {
                // A stream that was cancelled still hands over what it had
                // buffered; playing that would restart speech after a stop.
                guard !Task.isCancelled else { return }
                try player.schedule(piece)
                if !heardAny {
                    log.debug("natural voice: sound after \(ContinuousClock.now - self.began, privacy: .public)")
                    noteSound()
                }
                heardAny = true
            }
            player.endOfPiece()
        } catch {
            guard !Task.isCancelled else { return }
            // Use the phone's voice for the rest of this reply rather than
            // wait on a service that just failed. A sentence that was cut off
            // part way is not repeated.
            fellBack = true
            summary?.problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            log.error("natural voice failed, using the phone's: \(error.localizedDescription, privacy: .public)")
            player.endOfPiece()
            if !heardAny {
                await player.drain()
                guard !Task.isCancelled else { return }
                noteSound()
                await system.speak(sentence.text)
            }
        }
    }

    private func noteSound() {
        guard !soundStarted else { return }
        soundStarted = true
        summary?.soundAfter = ContinuousClock.now - began
        onSound?()
    }

    private func activateSession() {
        guard !sessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        sessionActive = true
    }

    private func deactivateSession() {
        guard sessionActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        sessionActive = false
    }
}

/// The phone's own synthesizer: no network, no cost, always there.
@MainActor
private final class SystemVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    /// The utterance being waited on. Tracked by identity: after `stop()`, the
    /// cancellation for an old one arrives late and must not end the next.
    private var current: ObjectIdentifier?
    private var waiter: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Says `text` and returns when it has been said, or speech was stopped.
    func speak(_ text: String) async {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        current = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiter = $0 }
        } onCancel: {
            Task { @MainActor in self.stop() }
        }
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        current = nil
        release()
    }

    private func ended(_ id: ObjectIdentifier) {
        guard current == id else { return }
        current = nil
        release()
    }

    private func release() {
        waiter?.resume()
        waiter = nil
    }

    /// The highest-quality voice installed for the device language. People who
    /// have downloaded a Premium or Enhanced voice in Settings get it for free.
    private static let bestVoice: AVSpeechSynthesisVoice? = {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(prefix) }
        let ranked = candidates.sorted { lhs, rhs in
            if lhs.quality.rawValue != rhs.quality.rawValue { return lhs.quality.rawValue > rhs.quality.rawValue }
            // Same quality: prefer the exact regional match (en-US over en-GB for a US device).
            return (lhs.language == language ? 1 : 0) > (rhs.language == language ? 1 : 0)
        }
        return ranked.first ?? AVSpeechSynthesisVoice(language: language)
    }()

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }
}
