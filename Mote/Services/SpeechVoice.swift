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
                // A speaker held open reports silence between replies; that
                // must not overwrite the microphone's level while listening.
                guard let self, self.pump != nil else { return }
                self.loudest = max(self.loudest, level)
                self.onLevel?(level)
            }
        }
    }
    /// True while anything is queued or sounding (silently or not).
    var isSpeaking: Bool { pump != nil }

    /// Plays what is already queued without sound, at its own pace, so its
    /// captions stay in step. Can change mid-reply, either way.
    var muted: Bool {
        get { player.muted }
        set { player.muted = newValue }
    }
    /// Called once per reply, at the moment sound actually starts. Until then
    /// Mote is still fetching its voice, which is not yet speaking.
    var onSound: (() -> Void)?
    /// Called with the sentence that has just started to sound, and with nil
    /// when speech ends. Sentences are fetched ahead of being played, so this
    /// follows the player's clock rather than the order they were queued in.
    var onSentence: ((String?) -> Void)?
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
    private let player = StreamedAudioPlayer()
    private let system = SystemVoice()
    private var feed: AsyncStream<Sentence>.Continuation?
    private var pump: Task<Void, Never>?
    private var neural = true
    private var soundStarted = false
    /// When each queued sentence starts, on the player's clock.
    private var timeline: [(start: Double, text: String)] = []
    private var sounding: String?
    private var ticker: Task<Void, Never>?
    private var began = ContinuousClock.now
    private var loudest = 0.0
    private let log = Logger(subsystem: "com.gsv.mote", category: "voice")

    /// Starts the audio now, while the app is still on screen, so that
    /// nothing has to start once it isn't (screen sharing).
    func warmUp() {
        do {
            try player.warmUp()
            Breadcrumbs.shared.note("audio: started ahead of time")
        } catch {
            Breadcrumbs.shared.note("audio: couldn't start ahead of time (\(error.localizedDescription))")
        }
    }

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
        timeline = []
        sounding = nil
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                self?.noteSentence()
            }
        }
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
        ticker?.cancel()
        ticker = nil
        timeline = []
        if sounding != nil {
            sounding = nil
            onSentence?(nil)
        }
        player.stop()
        VoiceIO.shared.release()
    }

    private func say(_ sentence: Sentence) async {
        guard let audio = sentence.audio, !fellBack else {
            await sayWithPhoneVoice(sentence.text)
            return
        }
        var heardAny = false
        do {
            for try await piece in audio {
                // A stream that was cancelled still hands over what it had
                // buffered; playing that would restart speech after a stop.
                guard !Task.isCancelled else { return }
                if !heardAny { timeline.append((player.nextStart, sentence.text)) }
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
            Breadcrumbs.shared.note("voice: natural voice failed (\(error.localizedDescription)); using the phone's")
            summary?.problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            log.error("natural voice failed, using the phone's: \(error.localizedDescription, privacy: .public)")
            player.endOfPiece()
            if !heardAny { await sayWithPhoneVoice(sentence.text) }
        }
    }

    /// The phone's own voice, rendered to audio and played through the same
    /// player, so it is timed and echo-cancelled like the neural one.
    private func sayWithPhoneVoice(_ text: String) async {
        var first = true
        for await buffer in system.render(text) {
            guard !Task.isCancelled else { return }
            if first { timeline.append((player.nextStart, text)) }
            do {
                try player.schedule(buffer)
            } catch {
                summary?.problem = error.localizedDescription
                return
            }
            if first { noteSound() }
            first = false
        }
    }

    /// Works out which streamed sentence the player has reached.
    private func noteSentence() {
        guard !timeline.isEmpty, let now = player.playerTime else { return }
        guard let current = Self.sentence(at: now, in: timeline), current != sounding else { return }
        sounding = current
        onSentence?(current)
    }

    /// The sentence sounding at `time`: the latest one whose start has been reached.
    nonisolated static func sentence(at time: Double, in timeline: [(start: Double, text: String)]) -> String? {
        timeline.last { $0.start <= time + 0.05 }?.text
    }

    private func noteSound() {
        guard !soundStarted else { return }
        soundStarted = true
        summary?.soundAfter = ContinuousClock.now - began
        onSound?()
    }
}

/// The phone's own synthesizer: no network, no cost, always there. Renders
/// to audio rather than playing it, so it goes through `VoiceIO` like
/// everything else Mote says.
@MainActor
private final class SystemVoice {
    private let synthesizer = AVSpeechSynthesizer()

    /// `text` as audio in `VoiceIO.voiceFormat`, a buffer at a time.
    func render(_ text: String) -> AsyncStream<AVAudioPCMBuffer> {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        let format = VoiceIO.shared.voiceFormat
        let (stream, continuation) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        let converter = AudioBufferConverter()
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                // An empty buffer marks the end.
                continuation.finish()
                return
            }
            if let converted = try? converter.convert(pcm, to: format) { continuation.yield(converted) }
        }
        continuation.onTermination = { [weak self] reason in
            guard case .cancelled = reason else { return }
            Task { @MainActor in self?.stop() }
        }
        return stream
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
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
}
