import Foundation
import Testing
@testable import Mote

@Suite struct PCMChunkerTests {
    private func bytes(_ samples: [Int16]) -> Data {
        var data = Data()
        for sample in samples {
            let bits = UInt16(bitPattern: sample)
            data.append(UInt8(bits & 0xFF))
            data.append(UInt8(bits >> 8))
        }
        return data
    }

    @Test func readsLittleEndianSamples() {
        var chunker = PCMChunker()
        #expect(chunker.push(bytes([0, 16_384, -32_768, 32_767])) == [0, 0.5, -1, 32_767.0 / 32_768])
    }

    @Test func aSampleSplitAcrossTwoPiecesIsKeptWhole() {
        let all = bytes([1_000, -2_000, 3_000])
        var chunker = PCMChunker()
        // Cut in the middle of the second sample.
        let first = chunker.push(all.prefix(3))
        let second = chunker.push(all.suffix(from: 3))
        var whole = PCMChunker()
        #expect(first.count == 1)
        #expect(first + second == whole.push(all))
    }

    @Test func emptyDataGivesNothing() {
        var chunker = PCMChunker()
        #expect(chunker.push(Data()).isEmpty)
    }
}

@Suite struct PlaybackQueueTests {
    @Test func audioQueuedBackToBackEndsAfterItsTotalLength() {
        var queue = PlaybackQueue()
        queue.queue(seconds: 2, playerTime: 0)
        queue.queue(seconds: 3, playerTime: 0.5)
        #expect(queue.remaining(playerTime: 0.5) == 4.5)
        #expect(queue.remaining(playerTime: 5) == 0)
    }

    @Test func audioQueuedAfterASilenceStartsFromNowNotFromWhereTheQueueEnded() {
        // "Let me check." (1 s), six seconds of searching, then a 5 s answer.
        // If the player's clock kept running, the answer must still get its
        // full five seconds rather than being counted as already played.
        var queue = PlaybackQueue()
        queue.queue(seconds: 1, playerTime: 0)
        queue.queue(seconds: 5, playerTime: 7)
        #expect(queue.remaining(playerTime: 7) == 5)
        #expect(queue.remaining(playerTime: 12) == 0)
    }

    @Test func aClockThatPausesInSilenceGivesTheSameAnswer() {
        var queue = PlaybackQueue()
        queue.queue(seconds: 1, playerTime: 0)
        queue.queue(seconds: 5, playerTime: 1)
        #expect(queue.remaining(playerTime: 1) == 5)
    }

    @Test func nothingQueuedMeansNothingRemaining() {
        #expect(PlaybackQueue().remaining(playerTime: 3) == 0)
    }
}

@Suite struct CaptionTests {
    private let timeline: [(start: Double, text: String)] = [(0, "Let me check."), (7, "It's 39 degrees."), (9.5, "Bring a coat.")]

    @Test func theCaptionIsTheSentenceThePlayerHasReached() {
        #expect(SpeechVoice.sentence(at: 0, in: timeline) == "Let me check.")
        #expect(SpeechVoice.sentence(at: 5, in: timeline) == "Let me check.", "still up during the silence of a search")
        #expect(SpeechVoice.sentence(at: 7, in: timeline) == "It's 39 degrees.")
        #expect(SpeechVoice.sentence(at: 30, in: timeline) == "Bring a coat.")
    }

    @Test func aSentenceFetchedAheadIsNotShownBeforeItSounds() {
        // The second sentence is queued while the first is still playing.
        #expect(SpeechVoice.sentence(at: 6.8, in: timeline) == "Let me check.")
        #expect(SpeechVoice.sentence(at: 0, in: []) == nil)
    }

    @MainActor @Test func aTextAnswerStaysUpLongEnoughToRead() {
        #expect(Conversation.readingTime(for: "Yes.") == .seconds(6))
        #expect(Conversation.readingTime(for: Array(repeating: "word", count: 40).joined(separator: " ")) == .seconds(18))
        #expect(Conversation.readingTime(for: Array(repeating: "word", count: 500).joined(separator: " ")) == .seconds(60))
    }

    @Test func captionsFitTheSmallestPhoneAndStopGrowingOnAnIPad() {
        #expect(OrbView.captionWidth(orb: 140) <= 320 - 2 * 12)
        #expect(OrbView.captionWidth(orb: 260) == 460)
    }
}

@Suite struct AudioLevelTests {
    @Test func silenceIsZeroAndLoudSpeechIsOne() {
        #expect(AudioLevel.level(rms: 0) == 0)
        #expect(AudioLevel.level(rms: 0.001) == 0, "-60 dB is below the quiet-room floor")
        #expect(AudioLevel.level(rms: 1) == 1)
    }

    @Test func ordinarySpeechLandsInTheMiddle() {
        // -30 dB is half way between the -50 dB floor and the -10 dB ceiling.
        #expect(abs(AudioLevel.level(rms: pow(10, -30.0 / 20)) - 0.5) < 0.001)
    }
}

@Suite struct OrbCaptionTests {
    @Test func restHasNoCaption() {
        #expect(OrbView.captionText(phase: .idle, heard: "") == nil)
    }

    @Test func everyActivePhaseIsNamed() {
        for phase in OrbPhase.allCases where phase != .idle {
            #expect(OrbView.captionText(phase: phase, heard: "") != nil)
        }
    }

    @Test func wordsHeardReplaceTheListeningLabel() {
        #expect(OrbView.captionText(phase: .listening, heard: "") == "Listening")
        #expect(OrbView.captionText(phase: .listening, heard: "", microphoneOn: false) == "Microphone off")
        #expect(OrbView.captionText(phase: .listening, heard: " add a menu ") == "add a menu")
        #expect(OrbView.captionText(phase: .thinking, heard: "add a menu") == "Thinking", "only while listening")
    }

    @Test func longDictationShowsItsLatestWordsFromAWordBoundary() {
        let long = "put a hamburger menu in the top left and when I tap it show our chat history in a list please"
        let shown = OrbView.latest(of: long, limit: 40)
        #expect(shown.hasPrefix("…"))
        #expect(shown.hasSuffix("in a list please"))
        #expect(shown.count <= 41)
        #expect(long.contains(" " + shown.dropFirst()), "starts at a whole word")
        #expect(OrbView.latest(of: "short", limit: 40) == "short")
    }

    @Test func gettingReadyLooksLikeListeningButFaded() {
        #expect(OrbPhase.preparing.orbState == OrbPhase.listening.orbState)
        #expect(OrbPhase.preparing.opacity < OrbPhase.listening.opacity)
    }

    @Test func restListeningThinkingAndSpeakingAllLookDifferent() {
        let looks = [OrbPhase.idle, .listening, .thinking, .speaking].map(\.orbState)
        #expect(Set(looks).count == 4)
    }
}
