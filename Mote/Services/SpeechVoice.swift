import AVFoundation

/// Speaks Mote's replies with the system synthesizer.
///
/// This is the plain, free voice: fine for proving the loop, flat to listen to.
/// A neural voice or a realtime speech-to-speech engine replaces this class
/// without touching the conversation logic.
@MainActor
final class SpeechVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var finished: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

    /// Speaks `text` and returns when it has finished or been stopped.
    func speak(_ text: String) async {
        stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        await withCheckedContinuation { continuation in
            finished = continuation
            synthesizer.speak(utterance)
        }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        resume()
    }

    private func resume() {
        finished?.resume()
        finished = nil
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
        Task { @MainActor in self.resume() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.resume() }
    }
}
