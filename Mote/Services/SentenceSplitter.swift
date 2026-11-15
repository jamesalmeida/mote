import Foundation

/// Cuts a reply that arrives in arbitrary pieces into chunks worth speaking.
///
/// Speech should start as soon as there is a whole sentence, but a synthesizer
/// handed half a sentence stumbles at the seam. So this holds text back until
/// a sentence ends (terminal punctuation followed by a space, or a line break)
/// and doesn't emit a fragment too short to sound natural by itself.
///
/// A line break is different: the server sends one when Mote stops talking to
/// go and do something (a search, a change to the screen). Whatever was said
/// before it is spoken at once, however short, so "Let me check." is heard
/// while the work happens rather than after it.
struct SentenceSplitter {
    private var buffer = ""
    /// Shorter than this, a "sentence" ("Sure.", "Done.") waits for the next one.
    private let minimumLength = 24

    /// Adds newly arrived text and returns any chunks that are now complete.
    mutating func push(_ text: String) -> [String] {
        buffer += text
        var chunks: [String] = []
        var searchFrom = buffer.startIndex

        while let boundary = nextBoundary(from: searchFrom) {
            let candidate = buffer[buffer.startIndex..<boundary].trimmingCharacters(in: .whitespacesAndNewlines)
            let endsAtLineBreak = buffer[buffer.index(before: boundary)].isNewline
            if candidate.isEmpty {
                buffer.removeSubrange(buffer.startIndex..<boundary)
                searchFrom = buffer.startIndex
            } else if candidate.count >= minimumLength || endsAtLineBreak {
                chunks.append(candidate)
                buffer.removeSubrange(buffer.startIndex..<boundary)
                searchFrom = buffer.startIndex
            } else {
                // Too short to stand alone: keep it and look for the next ending.
                searchFrom = boundary
            }
        }
        return chunks
    }

    /// Whatever is left when the reply ends, however short.
    mutating func finish() -> String? {
        let rest = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        buffer = ""
        return rest.isEmpty ? nil : rest
    }

    /// The index just past the next sentence ending at or after `start`.
    private func nextBoundary(from start: String.Index) -> String.Index? {
        var index = start
        while index < buffer.endIndex {
            let character = buffer[index]
            let next = buffer.index(after: index)
            if character.isNewline {
                return next
            }
            // Punctuation only ends a sentence once the following space has
            // arrived; otherwise "5.5" or a still-arriving "..." would split.
            if ".!?…".contains(character), next < buffer.endIndex, buffer[next].isWhitespace {
                return next
            }
            index = next
        }
        return nil
    }
}
