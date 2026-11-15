import Foundation
import Testing
@testable import Mote

@Suite struct PhoneToolsTests {
    @Test func readsTheTimestampsModelsSend() throws {
        let withOffset = try PhoneTools.date("2026-11-15T15:00:00-06:00", named: "start")
        #expect(withOffset == Date(timeIntervalSince1970: 1_794_776_400))

        // Same instant written in UTC, and with fractional seconds.
        #expect(try PhoneTools.date("2026-11-15T21:00:00Z", named: "start") == withOffset)
        #expect(try PhoneTools.date("2026-11-15T21:00:00.000Z", named: "start") == withOffset)
    }

    @Test func aBareDateMeansLocalMidnight() throws {
        let date = try PhoneTools.date("2026-11-15", named: "start")
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        #expect(parts == DateComponents(year: 2026, month: 11, day: 15, hour: 0, minute: 0))
    }

    @Test func refusesWhatItCannotRead() {
        #expect(throws: PhoneTools.Failure.self) { try PhoneTools.date("tomorrow at three", named: "start") }
        #expect(throws: PhoneTools.Failure.self) { try PhoneTools.date("", named: "start") }
        #expect(throws: PhoneTools.Failure.self) { try PhoneTools.date(nil, named: "start") }
        #expect(throws: PhoneTools.Failure.self) { try PhoneTools.date(42, named: "start") }
    }

    @Test func tellsTheModelTheLocalTimeAndOffset() throws {
        let chicago = try #require(TimeZone(identifier: "America/Chicago"))
        let moment = Date(timeIntervalSince1970: 1_794_776_400) // 2026-11-15 15:00 in Chicago
        let now = MoteBackend.now(moment, in: chicago)
        #expect(now.contains("November 15, 2026"))
        #expect(now.contains("Sunday"))
        #expect(now.contains("3:00"))
        #expect(now.hasSuffix("time zone America/Chicago, UTC offset -06:00"))

        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        #expect(MoteBackend.now(moment, in: kolkata).hasSuffix("UTC offset +05:30"))
    }

    @Test func movingTheStartAloneKeepsTheEventTheSameLength() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), end = start.addingTimeInterval(1_800)
        let later = start.addingTimeInterval(7_200)
        let moved = try PhoneTools.movedTimes(start: start, end: end, newStart: later, newEnd: nil)
        #expect(moved.start == later)
        #expect(moved.end == later.addingTimeInterval(1_800))
    }

    @Test func givingOnlyANewEndResizesAndNeitherLeavesItAlone() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), end = start.addingTimeInterval(3_600)
        let longer = try PhoneTools.movedTimes(start: start, end: end, newStart: nil, newEnd: end.addingTimeInterval(1_800))
        #expect(longer.start == start)
        #expect(longer.end == end.addingTimeInterval(1_800))
        let same = try PhoneTools.movedTimes(start: start, end: end, newStart: nil, newEnd: nil)
        #expect(same.start == start && same.end == end)
    }

    @Test func anEventCannotBeMadeToEndBeforeItStarts() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(throws: PhoneTools.Failure.self) {
            try PhoneTools.movedTimes(start: start, end: start.addingTimeInterval(3_600), newStart: nil, newEnd: start.addingTimeInterval(-60))
        }
    }

    @Test func aCalendarIsFoundByNameWhateverTheCapitals() {
        let names = ["Home", "Work", "work "]
        #expect(PhoneTools.match("Work", in: names) == 1, "an exact match wins")
        #expect(PhoneTools.match(" home", in: names) == 0)
        #expect(PhoneTools.match("Gym", in: names) == nil)
    }

    @Test func aBlankArgumentCountsAsMissing() {
        #expect(PhoneTools.text("  ") == nil)
        #expect(PhoneTools.text(nil) == nil)
        #expect(PhoneTools.text(42) == nil)
        #expect(PhoneTools.text(" Dentist ") == "Dentist")
    }

    @Test func aRepeatingEventChangesOneDayUnlessAskedForAllFuture() {
        #expect(PhoneTools.span([:]) == .thisEvent)
        #expect(PhoneTools.span(["allFuture": false]) == .thisEvent)
        #expect(PhoneTools.span(["allFuture": true]) == .futureEvents)
    }
}
