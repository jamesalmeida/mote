import Foundation
import Testing
@testable import Mote

@MainActor
@Suite struct LiveActivityTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private typealias State = LiveActivityCenter.State

    private func state(_ arguments: [String: Any], existing: State? = nil) throws -> State {
        try LiveActivityCenter.state(from: arguments, existing: existing, now: now, iconExists: { $0 != "not.a.symbol" })
    }

    private func stamp(_ offset: TimeInterval) -> String {
        PhoneTools.timestamp(now.addingTimeInterval(offset))
    }

    @Test func aNewActivityNeedsATitle() throws {
        #expect(throws: LiveActivityCenter.Failure.self) { try state(["detail": "Gate B12"]) }
        #expect(try state(["title": "  Flight to Denver ", "detail": "Gate B12", "icon": "airplane"])
            == State(title: "Flight to Denver", detail: "Gate B12", icon: "airplane"))
    }

    @Test func fieldsLeftOutKeepTheirValuesAndEmptyTextClears() throws {
        let showing = State(title: "Flight", detail: "Gate B12", icon: "airplane")
        #expect(try state(["detail": "Boarding now"], existing: showing)
            == State(title: "Flight", detail: "Boarding now", icon: "airplane"))
        #expect(try state(["detail": "", "icon": ""], existing: showing) == State(title: "Flight"))
    }

    @Test func aCountdownRunsFromNowToAMomentWithinEightHours() throws {
        let made = try state(["title": "Meeting", "countsDownTo": stamp(3_600)])
        #expect(made.startsAt == now)
        #expect(made.endsAt == now.addingTimeInterval(3_600))
        #expect(throws: LiveActivityCenter.Failure.self) { try state(["title": "Meeting", "countsDownTo": stamp(-60)]) }
        #expect(throws: LiveActivityCenter.Failure.self) { try state(["title": "Trip", "countsDownTo": stamp(9 * 3_600)]) }
    }

    @Test func aPercentageReplacesACountdownAndTheOtherWayRound() throws {
        let counting = try state(["title": "Reading", "countsDownTo": stamp(600)])
        let measured = try state(["percent": 40], existing: counting)
        #expect(measured.progress == 0.4)
        #expect(measured.endsAt == nil)
        let countingAgain = try state(["countsDownTo": stamp(600)], existing: measured)
        #expect(countingAgain.progress == nil)
        #expect(countingAgain.endsAt != nil)
        #expect(throws: LiveActivityCenter.Failure.self) { try state(["title": "Reading", "percent": 140]) }
    }

    @Test func anIconThePhoneDoesNotHaveIsExplainedNotDrawnBlank() {
        #expect(throws: LiveActivityCenter.Failure.self) { try state(["title": "Flight", "icon": "not.a.symbol"]) }
    }

    @Test func keysAreSimpleAndTimerKeysAreReserved() throws {
        #expect(try LiveActivityCenter.checkKey("flight_1") == "flight_1")
        #expect(throws: LiveActivityCenter.Failure.self) { try LiveActivityCenter.checkKey("Flight") }
        #expect(throws: LiveActivityCenter.Failure.self) { try LiveActivityCenter.checkKey(nil) }
        #expect(throws: LiveActivityCenter.Failure.self) { try LiveActivityCenter.checkKey("timer_pasta") }
        #expect(MoteActivityAttributes(key: LiveActivityCenter.timerKey(UUID())).isTimer)
        #expect(!MoteActivityAttributes(key: "flight").isTimer)
    }
}
