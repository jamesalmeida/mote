import AVFoundation

/// Speaks Mote's replies with the system synthesizer.
///
/// This is the plain, free voice: fine for proving the loop, flat to listen to.
/// A neural voice or a realtime speech-to-speech engine replaces this class
/// without touching the conversation logic.
///
/// Replies arrive a sentence at a time, so speech is a queue: `enqueue` each
/// chunk as it is ready, then `finish()` to wait until the last one is spoken.
@MainActor
final class SpeechVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    /// Utterances handed to the synthesizer and not yet finished or cancelled.
    /// Tracked by identity: after `stop()`, cancellations for the old ones
    /// arrive late and must not be counted against whatever is queued next.
    private var pending: Set<ObjectIdentifier> = []
    private var waiter: CheckedContinuation<Void, Never>?
    private var sessionActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Adds `text` to what is being said. Starts speaking at once if idle.
    func enqueue(_ text: String) {
        activateSession()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        pending.insert(ObjectIdentifier(utterance))
        synthesizer.speak(utterance)
    }

    /// Returns when everything enqueued has been spoken, or speech was stopped.
    func finish() async {
        if !pending.isEmpty {
            await withCheckedContinuation { waiter = $0 }
        }
        deactivateSession()
    }

    /// Speaks one whole piece of text and returns when done.
    func speak(_ text: String) async {
        stop()
        enqueue(text)
        await finish()
    }

    /// Cuts speech off mid-word and drops anything queued.
    func stop() {
        if synthesizer.isSpeaking || !pending.isEmpty {
            synthesizer.stopSpeaking(at: .immediate)
        }
        // `didCancel` arrives per utterance, but only later; settle now so a
        // caller can start the next thing immediately.
        pending.removeAll()
        releaseWaiter()
    }

    private func utteranceEnded(_ id: ObjectIdentifier) {
        guard pending.remove(id) != nil else { return }
        if pending.isEmpty { releaseWaiter() }
    }

    private func releaseWaiter() {
        waiter?.resume()
        waiter = nil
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
        Task { @MainActor in self.utteranceEnded(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.utteranceEnded(id) }
    }
}
