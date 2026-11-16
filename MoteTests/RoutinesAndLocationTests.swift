import CoreLocation
import Foundation
import Testing
@testable import Mote

@Suite struct RoutineTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    /// Sunday 15 November 2026, 10:00 in Los Angeles.
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 10))!
    }

    private func plan(_ extra: [String: Any]) throws -> RoutineCenter.Routine {
        var arguments: [String: Any] = ["key": "morning_brief", "title": "Morning brief", "prompt": "Tell them their day."]
        arguments.merge(extra) { _, new in new }
        return try RoutineCenter.plan(arguments, now: now)
    }

    @Test func aDailyRoutineIsOneNotificationADay() throws {
        let routine = try plan(["time": "08:00"])
        #expect(routine.minuteOfDay == 480)
        #expect(routine.weekdays.isEmpty)
        #expect(RoutineCenter.triggers(for: routine, calendar: calendar) == [DateComponents(hour: 8, minute: 0)])
    }

    @Test func chosenDaysAreOneNotificationEach() throws {
        let routine = try plan(["time": "07:30", "days": ["mon", "wed", "FRI"]])
        #expect(routine.weekdays == [2, 4, 6])
        let triggers = RoutineCenter.triggers(for: routine, calendar: calendar)
        #expect(triggers.map(\.weekday) == [2, 4, 6])
        #expect(triggers.allSatisfy { $0.hour == 7 && $0.minute == 30 })
    }

    @Test func allSevenDaysIsTheSameAsEveryDay() throws {
        let routine = try plan(["time": "08:00", "days": ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]])
        #expect(routine.weekdays.isEmpty)
    }

    @Test func itNextFiresOnTheNextChosenDay() throws {
        // Now is Sunday morning; weekdays at eight means Monday.
        let weekdays = try plan(["time": "08:00", "days": ["mon", "tue", "wed", "thu", "fri"]])
        let next = try #require(RoutineCenter.next(weekdays, after: now, calendar: calendar))
        #expect(calendar.dateComponents([.day, .hour, .weekday], from: next) == DateComponents(day: 16, hour: 8, weekday: 2))
        // Every day at eight has already passed today, so tomorrow; at noon is still to come today.
        let later = try plan(["time": "12:00"])
        #expect(calendar.component(.day, from: try #require(RoutineCenter.next(later, after: now, calendar: calendar))) == 15)
    }

    @Test func aOneOffHappensOnceAndIsThenForgotten() throws {
        let routine = try plan(["at": "2026-11-15T18:00:00-08:00"])
        #expect(routine.minuteOfDay == nil)
        let at = try #require(routine.at)
        #expect(RoutineCenter.triggers(for: routine, calendar: calendar) == [DateComponents(year: 2026, month: 11, day: 15, hour: 18, minute: 0)])
        #expect(RoutineCenter.next(routine, after: now, calendar: calendar) == at)
        #expect(RoutineCenter.next(routine, after: at.addingTimeInterval(60), calendar: calendar) == nil)

        let daily = try plan(["key": "daily", "time": "08:00"])
        #expect(RoutineCenter.pending([routine, daily], now: at.addingTimeInterval(60)) == [daily])
        #expect(RoutineCenter.pending([routine, daily], now: now) == [routine, daily])
    }

    @Test func whatCantBeScheduledIsRefusedWithAReason() {
        #expect(throws: RoutineCenter.Failure.self) { try plan([:]) }
        #expect(throws: RoutineCenter.Failure.self) { try plan(["time": "25:00"]) }
        #expect(throws: RoutineCenter.Failure.self) { try plan(["time": "8am"]) }
        #expect(throws: RoutineCenter.Failure.self) { try plan(["time": "08:00", "days": ["someday"]]) }
        #expect(throws: RoutineCenter.Failure.self) { try plan(["at": "2026-11-15T09:00:00-08:00"]) }
        #expect(throws: RoutineCenter.Failure.self) { try plan(["time": "08:00", "prompt": "  "]) }
    }

    @Test func theModelIsToldTheScheduleAndTheNextTime() throws {
        let routine = try plan(["time": "07:05", "days": ["sat", "sun"]])
        let json = RoutineCenter.json(routine, now: now, calendar: calendar)
        #expect(json["time"] as? String == "07:05")
        #expect(json["days"] as? String == "sun, sat")
        #expect(json["nextAt"] as? String == "2026-11-21T07:05:00-08:00")
        #expect(RoutineCenter.json(try plan(["time": "07:05"]), now: now, calendar: calendar)["days"] as? String == "every day")
    }

    @Test func aFiredRoutineIsSaidToMoteWithItsMarker() {
        #expect(RoutineCenter.message(title: "Morning brief", prompt: "Tell them their day.") == "Routine: Morning brief. Tell them their day.")
    }
}

@Suite struct LocationTests {
    private func reading(accuracy: Double, age: TimeInterval, now: Date) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.774929, longitude: -122.419416),
            altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 0, timestamp: now.addingTimeInterval(-age)
        )
    }

    @Test func anOldOrVagueReadingIsNotReused() {
        let now = Date()
        #expect(LocationFinder.usable(reading(accuracy: 30, age: 10, now: now), now: now))
        #expect(!LocationFinder.usable(reading(accuracy: 30, age: 600, now: now), now: now))
        #expect(!LocationFinder.usable(reading(accuracy: 3_000, age: 10, now: now), now: now))
        #expect(!LocationFinder.usable(reading(accuracy: -1, age: 10, now: now), now: now))
    }

    @Test func theAnswerSaysWhereInWordsAndRoundsTheNumbers() {
        let now = Date()
        let answer = LocationFinder.describe(
            reading(accuracy: 12.4, age: 0, now: now),
            name: "Civic Center Plaza", area: "San Francisco, CA", address: "355 McAllister St, San Francisco, CA 94102", approximate: false
        )
        #expect(answer["latitude"] as? Double == 37.77493)
        #expect(answer["longitude"] as? Double == -122.41942)
        #expect(answer["accuracyMeters"] as? Int == 12)
        #expect(answer["area"] as? String == "San Francisco, CA")
        #expect(answer["placeName"] as? String == "Civic Center Plaza")
        #expect(answer["note"] == nil)
    }

    @Test func aPlaceNameThatOnlyRepeatsTheAddressIsLeftOut() {
        let now = Date()
        let answer = LocationFinder.describe(
            reading(accuracy: 20, age: 0, now: now),
            name: "355 McAllister St", area: nil, address: "355 McAllister St, San Francisco, CA 94102", approximate: true
        )
        #expect(answer["placeName"] == nil)
        #expect(answer["area"] == nil)
        #expect((answer["note"] as? String)?.contains("approximate") == true)
    }
}
