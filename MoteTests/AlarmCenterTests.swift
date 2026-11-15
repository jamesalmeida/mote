import Foundation
import Testing
@testable import Mote

@MainActor
@Suite struct AlarmCenterTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aTimerRingsItsLengthFromNow() throws {
        let plan = try AlarmCenter.plan(kind: .timer, seconds: 600, at: nil, label: "  Pasta ", now: now)
        #expect(plan == .init(kind: .timer, label: "Pasta", firesAt: now.addingTimeInterval(600)))
    }

    @Test func aTimerNeedsALengthBetweenASecondAndADay() {
        #expect(throws: AlarmCenter.Failure.self) { try AlarmCenter.plan(kind: .timer, seconds: nil, at: nil, label: nil, now: now) }
        #expect(throws: AlarmCenter.Failure.self) { try AlarmCenter.plan(kind: .timer, seconds: 0, at: nil, label: nil, now: now) }
        #expect(throws: AlarmCenter.Failure.self) { try AlarmCenter.plan(kind: .timer, seconds: .infinity, at: nil, label: nil, now: now) }
        #expect(throws: AlarmCenter.Failure.self) { try AlarmCenter.plan(kind: .timer, seconds: 86_401, at: nil, label: nil, now: now) }
        #expect(throws: Never.self) { try AlarmCenter.plan(kind: .timer, seconds: 86_400, at: nil, label: nil, now: now) }
    }

    @Test func anAlarmMustBeInTheFutureAndWithinAYear() throws {
        let tomorrow = now.addingTimeInterval(86_400)
        #expect(try AlarmCenter.plan(kind: .alarm, seconds: nil, at: tomorrow, label: nil, now: now).firesAt == tomorrow)
        // "Seven" heard in the evening and read as this morning: refused, with a hint.
        #expect(throws: AlarmCenter.Failure.self) {
            try AlarmCenter.plan(kind: .alarm, seconds: nil, at: now.addingTimeInterval(-3_600), label: nil, now: now)
        }
        #expect(throws: AlarmCenter.Failure.self) {
            try AlarmCenter.plan(kind: .alarm, seconds: nil, at: now.addingTimeInterval(400 * 86_400), label: nil, now: now)
        }
        #expect(throws: AlarmCenter.Failure.self) { try AlarmCenter.plan(kind: .alarm, seconds: nil, at: nil, label: nil, now: now) }
    }

    @Test func whatHasRungIsDroppedAndTheRestComeSoonestFirst() {
        let entry = { (offset: TimeInterval, kind: AlarmCenter.Kind) in
            AlarmCenter.Entry(id: UUID(), kind: kind, label: "", firesAt: self.now.addingTimeInterval(offset))
        }
        let rung = entry(-5, .timer), later = entry(3_600, .alarm), sooner = entry(60, .timer)
        #expect(AlarmCenter.pending([rung, later, sooner], now: now) == [sooner, later])
    }

    @Test func anUnnamedOneIsCalledByItsKind() {
        #expect(AlarmCenter.Entry(id: UUID(), kind: .timer, label: "", firesAt: now).title == "Timer")
        #expect(AlarmCenter.Entry(id: UUID(), kind: .alarm, label: "", firesAt: now).title == "Alarm")
        #expect(AlarmCenter.Entry(id: UUID(), kind: .alarm, label: "Gym", firesAt: now).title == "Gym")
    }
}
