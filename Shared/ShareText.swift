import Foundation

/// How things shared from another app become one message to Mote. Kept apart
/// from the share extension's screen so the app's tests can reach it.
enum ShareText {
    /// Leaves room for the person's note inside the server's limit on one message.
    static let mostSharedCharacters = 3_500

    /// Distinct pieces, in order, clipped to what one message can carry.
    static func joined(_ pieces: [String]) -> String {
        var seen = Set<String>()
        let distinct = pieces
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return String(distinct.joined(separator: "\n").prefix(mostSharedCharacters))
    }

    /// The words that go to Mote: the note, and what was shared, each marked
    /// so the model can tell the person's own words from the shared material.
    /// Empty when there are only pictures; the server says so to the model.
    static func message(note: String, sharedText: String) -> String {
        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (words.isEmpty, sharedText.isEmpty) {
        case (true, true): return ""
        case (false, true): return words
        case (true, false): return "I'm sharing this with you from another app:\n\n\(sharedText)"
        case (false, false): return "\(words)\n\nShared with this, from another app:\n\n\(sharedText)"
        }
    }
}
