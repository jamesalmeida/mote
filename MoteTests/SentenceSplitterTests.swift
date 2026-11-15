import Testing
@testable import Mote

@Suite struct SentenceSplitterTests {
    /// Feeds `pieces` in order and returns every chunk spoken, including the tail.
    private func chunks(_ pieces: [String]) -> [String] {
        var splitter = SentenceSplitter()
        var spoken = pieces.flatMap { splitter.push($0) }
        if let rest = splitter.finish() { spoken.append(rest) }
        return spoken
    }

    @Test func holdsTextUntilASentenceEnds() {
        var splitter = SentenceSplitter()
        #expect(splitter.push("Octopuses have three hearts, two for the gills").isEmpty)
        #expect(splitter.push(" and one for the body.").isEmpty, "no space after the period yet, so it could still be mid-token")
        #expect(splitter.push(" Their blood") == ["Octopuses have three hearts, two for the gills and one for the body."])
        #expect(splitter.finish() == "Their blood")
    }

    @Test func splitsOnEverySentenceWhenLongEnough() {
        #expect(chunks(["The moon affects Earth's tides. It drifts away a little every year! Did you know that?"]) == [
            "The moon affects Earth's tides.",
            "It drifts away a little every year!",
            "Did you know that?",
        ])
    }

    @Test func shortSentencesWaitForCompany() {
        // "Done." alone would be a clipped little utterance; it rides with the next sentence.
        #expect(chunks(["Done. There's a menu button in the top left now. Tap it."]) == [
            "Done. There's a menu button in the top left now.",
            "Tap it.",
        ])
    }

    @Test func numbersAndPiecewiseArrivalDoNotSplitEarly() {
        let pieces = ["I'm Claude Opus 5", ".5, made by Anthro", "pic. Nice to", " meet you."]
        #expect(chunks(pieces) == ["I'm Claude Opus 5.5, made by Anthropic.", "Nice to meet you."])
    }

    @Test func aLineBreakEndsAChunk() {
        // The server puts a line break between text written before and after a tool call.
        #expect(chunks(["I'll add that for you now\nThere's a gear button in the top right."]) == [
            "I'll add that for you now",
            "There's a gear button in the top right.",
        ])
    }

    @Test func emptyAndWhitespaceOnlyRepliesSayNothing() {
        #expect(chunks([]).isEmpty)
        #expect(chunks(["  \n "]).isEmpty)
    }

    @Test func wordsBeforeALineBreakAreSpokenAtOnceHoweverShort() {
        // "Let me check." and then a search: the break arrives when the search
        // starts, and the short sentence must not wait for the answer.
        var splitter = SentenceSplitter()
        #expect(splitter.push("Let me check.").isEmpty)
        #expect(splitter.push("\n") == ["Let me check."])
        #expect(splitter.push("It's 39 degrees and cloudy in Denver.").isEmpty)
        #expect(splitter.finish() == "It's 39 degrees and cloudy in Denver.")
    }

    @Test func blankLinesProduceNothing() {
        var splitter = SentenceSplitter()
        #expect(splitter.push("\n\n").isEmpty)
        #expect(splitter.finish() == nil)
    }
}
