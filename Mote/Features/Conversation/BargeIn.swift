import Foundation

/// Whether words heard while Mote is answering are the person talking over
/// it. Echo cancellation (`VoiceIO`) keeps Mote's own voice out of the
/// microphone; this keeps out what is left: a stray syllable, a cough read
/// as a word, and anything that is really Mote's own sentence leaking
/// through before the echo cancellation has settled. Pure.
enum BargeIn {
    /// Words that interrupt on their own.
    static let cues: Set<String> = ["stop", "wait", "no", "hold", "hang", "actually", "sorry", "pause", "quiet", "enough", "okay", "ok"]

    static func counts(_ heard: String, saying: String, settled: Bool) -> Bool {
        guard settled else { return false }
        let words = Self.words(heard)
        guard !words.isEmpty else { return false }
        // Mote's own sentence coming back through the speaker.
        let own = Set(Self.words(saying))
        if !own.isEmpty, words.count >= 2 {
            let shared = words.filter(own.contains).count
            if Double(shared) / Double(words.count) >= 0.7 { return false }
        }
        if words.count >= 2 { return true }
        return cues.contains(words[0])
    }

    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
    }
}
