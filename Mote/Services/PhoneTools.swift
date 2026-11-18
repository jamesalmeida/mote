import EventKit
import Foundation
import UIKit

/// What Mote can do on the phone itself: read and add calendar events and
/// reminders, set timers and alarms, say where the phone is, schedule
/// routines, and keep Live Activities on the lock screen. The model can only name one of these tools and pass arguments;
/// everything that touches the person's data is native code here.
///
/// Access is requested the first time a tool needs it, never at launch.
@MainActor
final class PhoneTools {
    static let shared = PhoneTools()

    enum Failure: LocalizedError {
        case refused(String)
        case badRequest(String)
        case unknownTool(String)

        var errorDescription: String? {
            switch self {
            case .refused(let what):
                "The person has not allowed Mote to use their \(what). They can allow it in the Settings app, under Mote."
            case .badRequest(let detail): detail
            case .unknownTool(let name): "This version of Mote can't do \"\(name)\" on the phone."
            }
        }
    }

    /// A calendar event as the app's lists and the model both see it.
    struct Event: Identifiable, Equatable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var allDay: Bool
        var location: String?
        var calendar: String
        /// One of a repeating series; `start` says which one.
        var repeats = false
        /// The calendar's colour, as #RRGGBB.
        var color: String? = nil
    }

    struct Reminder: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var due: Date?
        var list: String
    }

    private let store = EKEventStore()
    private static let maxItems = 100
    private static let maxRangeDays = 60.0

    // MARK: Tools (called with the model's JSON arguments)

    /// Asks for whatever access `tool` needs, which is the only step that can
    /// wait on the person. Throws if they refuse.
    func prepare(tool: String) async throws {
        if tool.hasPrefix("calendar.") {
            try await requireCalendarAccess()
        } else if tool.hasPrefix("reminders.") {
            try await requireRemindersAccess()
        } else if tool == "timer.start" || tool == "alarm.set" {
            await AlarmCenter.shared.prepare()
        } else if tool == "location.current" {
            try await LocationFinder.shared.prepare()
        } else if tool == "routine.set" {
            await RoutineCenter.shared.prepare()
        }
    }

    /// Runs one tool and returns something `JSONSerialization` can encode.
    func run(tool: String, arguments: [String: Any]) async throws -> Any {
        switch tool {
        case "calendar.events":
            let from = try Self.date(arguments["from"], named: "from")
            let to = try Self.date(arguments["to"], named: "to")
            return try await events(from: from, to: to).map(Self.json)
        case "calendar.create":
            return Self.json(try await createEvent(arguments))
        case "calendar.update":
            return Self.json(try await updateEvent(arguments))
        case "calendar.delete":
            return Self.json(try await deleteEvent(arguments))
        case "calendar.calendars":
            return try await calendars()
        case "reminders.list":
            return try await openReminders().map(Self.json)
        case "reminders.update":
            return Self.json(try await updateReminder(arguments))
        case "reminders.delete":
            return Self.json(try await deleteReminder(arguments))
        case "reminders.lists":
            return try await reminderLists()
        case "reminders.create":
            return Self.json(try await createReminder(arguments))
        case "reminders.complete":
            guard let id = arguments["id"] as? String else { throw Failure.badRequest("reminders.complete needs an id.") }
            return Self.json(try await completeReminder(id: id))
        case "timer.start":
            let seconds = (arguments["seconds"] as? NSNumber)?.doubleValue
            let plan = try AlarmCenter.plan(kind: .timer, seconds: seconds, at: nil, label: arguments["label"] as? String, now: .now)
            return Self.json(try await AlarmCenter.shared.set(plan))
        case "alarm.set":
            let at = try Self.date(arguments["at"], named: "at")
            let plan = try AlarmCenter.plan(kind: .alarm, seconds: nil, at: at, label: arguments["label"] as? String, now: .now)
            return Self.json(try await AlarmCenter.shared.set(plan))
        case "alarms.list":
            AlarmCenter.shared.refresh()
            return AlarmCenter.shared.entries.map(Self.json)
        case "alarms.cancel":
            guard let id = (arguments["id"] as? String).flatMap(UUID.init(uuidString:)) else {
                throw Failure.badRequest("alarms.cancel needs the id from the list of timers and alarms.")
            }
            return Self.json(try AlarmCenter.shared.cancel(id: id))
        case "location.current":
            return try await LocationFinder.shared.current()
        case "permissions.list":
            return await PermissionCenter.shared.list()
        case "routine.set":
            let routine = try await RoutineCenter.shared.set(RoutineCenter.plan(arguments, now: .now))
            return RoutineCenter.json(routine, now: .now, calendar: .current)
        case "routine.remove":
            guard let key = arguments["key"] as? String else { throw Failure.badRequest("routine.remove needs the routine's key.") }
            return RoutineCenter.json(try RoutineCenter.shared.remove(key: key), now: .now, calendar: .current)
        case "routine.list":
            RoutineCenter.shared.refresh()
            return RoutineCenter.shared.routines.map { RoutineCenter.json($0, now: .now, calendar: .current) }
        case "screen.share":
            guard UIApplication.shared.applicationState == .active else {
                throw Failure.badRequest("The Start Broadcast sheet can only be shown while Mote is on screen.")
            }
            // Asked, not assumed: a broadcast the system ended on its own would otherwise block a new one.
            if await ScreenShare.shared.isAlive() {
                return ["sharing": true, "note": "They are already sharing their screen. A picture of it comes with each thing they say."]
            }
            ScreenShare.shared.present()
            return ["sharing": false, "note": "The phone is showing the Start Broadcast sheet. Sharing begins when they tap Start Broadcast on it."]
        case "screen.stop":
            guard ScreenShare.shared.isActive else { return ["sharing": false, "note": "They weren't sharing their screen."] }
            ScreenShare.shared.stop()
            return ["sharing": false]
        case "activity.set":
            return try await LiveActivityCenter.shared.set(arguments)
        case "activity.end":
            return try await LiveActivityCenter.shared.end(arguments)
        case "activity.list":
            return LiveActivityCenter.shared.list()
        default:
            throw Failure.unknownTool(tool)
        }
    }

    // MARK: Calendar

    func events(from: Date, to: Date) async throws -> [Event] {
        try await requireCalendarAccess()
        guard to > from else { throw Failure.badRequest("The end of the range must be after its start.") }
        let end = min(to, from.addingTimeInterval(Self.maxRangeDays * 86_400))
        let predicate = store.predicateForEvents(withStart: from, end: end, calendars: nil)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(Self.maxItems)
            .map(Self.event)
    }

    private func createEvent(_ arguments: [String: Any]) async throws -> Event {
        try await requireCalendarAccess()
        guard let title = (arguments["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw Failure.badRequest("An event needs a title.")
        }
        let calendar = try eventCalendar(named: arguments["calendar"] as? String)
        let start = try Self.date(arguments["start"], named: "start")
        let allDay = arguments["allDay"] as? Bool ?? false
        let end = try (arguments["end"] as? String).flatMap { $0.isEmpty ? nil : $0 }.map { try Self.date($0, named: "end") }
            ?? start.addingTimeInterval(allDay ? 0 : 3_600)
        guard end >= start else { throw Failure.badRequest("An event can't end before it starts.") }

        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = end
        event.isAllDay = allDay
        event.location = (arguments["location"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        event.notes = (arguments["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        try store.save(event, span: .thisEvent, commit: true)
        return Self.event(event)
    }

    /// Changes an event. Fields left out stay as they are; moving the start
    /// without giving an end keeps the event the same length.
    private func updateEvent(_ arguments: [String: Any]) async throws -> Event {
        try await requireCalendarAccess()
        let event = try findEvent(arguments)
        try requireWritable(event.calendar, what: "event")

        if let title = Self.text(arguments["title"]) { event.title = title }
        if let allDay = arguments["allDay"] as? Bool { event.isAllDay = allDay }
        let start = try (arguments["start"] as? String).flatMap { $0.isEmpty ? nil : $0 }.map { try Self.date($0, named: "start") }
        let end = try (arguments["end"] as? String).flatMap { $0.isEmpty ? nil : $0 }.map { try Self.date($0, named: "end") }
        let times = try Self.movedTimes(start: event.startDate, end: event.endDate, newStart: start, newEnd: end)
        event.startDate = times.start
        event.endDate = times.end
        if let location = arguments["location"] as? String { event.location = location.isEmpty ? nil : location }
        if let notes = arguments["notes"] as? String { event.notes = notes.isEmpty ? nil : notes }
        if let name = Self.text(arguments["calendar"]) { event.calendar = try eventCalendar(named: name) }

        try store.save(event, span: Self.span(arguments), commit: true)
        return Self.event(event)
    }

    /// Removes an event and returns what was removed, so it can be said back.
    private func deleteEvent(_ arguments: [String: Any]) async throws -> Event {
        try await requireCalendarAccess()
        let event = try findEvent(arguments)
        try requireWritable(event.calendar, what: "event")
        let removed = Self.event(event)
        try store.remove(event, span: Self.span(arguments), commit: true)
        return removed
    }

    private func calendars() async throws -> [[String: Any]] {
        try await requireCalendarAccess()
        let preferred = store.defaultCalendarForNewEvents?.calendarIdentifier
        return store.calendars(for: .event).map {
            ["name": $0.title, "canAddAndChange": $0.allowsContentModifications, "usedByDefault": $0.calendarIdentifier == preferred]
        }
    }

    /// The event an id names. A repeating event's occurrences share one id,
    /// so `occurrenceStart` picks which; without it, the next one is used.
    private func findEvent(_ arguments: [String: Any]) throws -> EKEvent {
        guard let id = Self.text(arguments["id"]) else {
            throw Failure.badRequest("An event id is required. Read the events first to get it.")
        }
        if let text = Self.text(arguments["occurrenceStart"]) {
            let moment = try Self.date(text, named: "occurrenceStart")
            let predicate = store.predicateForEvents(
                withStart: moment.addingTimeInterval(-86_400), end: moment.addingTimeInterval(86_400), calendars: nil
            )
            let matches = store.events(matching: predicate).filter { $0.eventIdentifier == id }
            if let nearest = matches.min(by: {
                abs($0.startDate.timeIntervalSince(moment)) < abs($1.startDate.timeIntervalSince(moment))
            }) {
                return nearest
            }
        }
        guard let event = store.event(withIdentifier: id) else {
            throw Failure.badRequest("There is no event with that id. Read the events again for current ids.")
        }
        return event
    }

    /// The calendar a new or moved event goes in: the one named, or the phone's default.
    private func eventCalendar(named name: String?) throws -> EKCalendar {
        guard let name = Self.text(name) else {
            guard let calendar = store.defaultCalendarForNewEvents else {
                throw Failure.badRequest("The phone has no calendar that new events can be added to.")
            }
            return calendar
        }
        let writable = store.calendars(for: .event).filter(\.allowsContentModifications)
        guard let match = Self.match(name, in: writable.map(\.title)) else {
            throw Failure.badRequest("There is no calendar called \"\(name)\" that events can be added to. The ones that can: \(writable.map(\.title).joined(separator: ", ")).")
        }
        return writable[match]
    }

    private func requireWritable(_ calendar: EKCalendar?, what: String) throws {
        guard let calendar, !calendar.allowsContentModifications else { return }
        throw Failure.badRequest("That \(what) is in \"\(calendar.title)\", which can only be read (a subscribed or shared calendar), so it can't be changed here.")
    }

    // MARK: Rules (pure, so they can be tested)

    /// New start and end for an event being moved or resized.
    nonisolated static func movedTimes(start: Date, end: Date, newStart: Date?, newEnd: Date?) throws -> (start: Date, end: Date) {
        let movedStart = newStart ?? start
        // Moving the start alone carries the end with it.
        let movedEnd = newEnd ?? movedStart.addingTimeInterval(end.timeIntervalSince(start))
        guard movedEnd >= movedStart else { throw Failure.badRequest("An event can't end before it starts.") }
        return (movedStart, movedEnd)
    }

    /// Index of the name the person most plausibly meant: exact first, ignoring case and spaces.
    nonisolated static func match(_ wanted: String, in names: [String]) -> Int? {
        let fold = { (text: String) in text.trimmingCharacters(in: .whitespaces).lowercased() }
        return names.firstIndex { $0 == wanted } ?? names.firstIndex { fold($0) == fold(wanted) }
    }

    /// A text argument, or nil when it is missing or blank.
    nonisolated static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Changes to a repeating event apply to that one occurrence unless asked otherwise.
    nonisolated static func span(_ arguments: [String: Any]) -> EKSpan {
        arguments["allFuture"] as? Bool == true ? .futureEvents : .thisEvent
    }

    // MARK: Reminders

    func openReminders() async throws -> [Reminder] {
        try await requireRemindersAccess()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let store = store
        let all: [Reminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                // Mapped here because EKReminder isn't safe to carry across threads.
                continuation.resume(returning: (found ?? []).map(Self.reminder))
            }
        }
        // Due soonest first; undated ones after, alphabetically.
        return Array(all.sorted {
            switch ($0.due, $1.due) {
            case let (a?, b?): a < b
            case (_?, nil): true
            case (nil, _?): false
            case (nil, nil): $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }.prefix(Self.maxItems))
    }

    private func createReminder(_ arguments: [String: Any]) async throws -> Reminder {
        try await requireRemindersAccess()
        guard let title = (arguments["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw Failure.badRequest("A reminder needs a title.")
        }
        let list = try reminderList(named: arguments["list"] as? String)
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        reminder.notes = (arguments["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let dueText = arguments["due"] as? String, !dueText.isEmpty {
            Self.setDue(try Self.date(dueText, named: "due"), on: reminder)
        }
        try store.save(reminder, commit: true)
        return Self.reminder(reminder)
    }

    /// Changes a reminder. Fields left out stay as they are; an empty `due` removes the date.
    private func updateReminder(_ arguments: [String: Any]) async throws -> Reminder {
        try await requireRemindersAccess()
        let reminder = try findReminder(arguments)
        if let title = Self.text(arguments["title"]) { reminder.title = title }
        if let notes = arguments["notes"] as? String { reminder.notes = notes.isEmpty ? nil : notes }
        if let dueText = arguments["due"] as? String {
            Self.setDue(dueText.isEmpty ? nil : try Self.date(dueText, named: "due"), on: reminder)
        }
        if let done = arguments["done"] as? Bool { reminder.isCompleted = done }
        if let name = Self.text(arguments["list"]) { reminder.calendar = try reminderList(named: name) }
        try store.save(reminder, commit: true)
        return Self.reminder(reminder)
    }

    private func deleteReminder(_ arguments: [String: Any]) async throws -> Reminder {
        try await requireRemindersAccess()
        let reminder = try findReminder(arguments)
        let removed = Self.reminder(reminder)
        try store.remove(reminder, commit: true)
        return removed
    }

    private func reminderLists() async throws -> [[String: Any]] {
        try await requireRemindersAccess()
        let preferred = store.defaultCalendarForNewReminders()?.calendarIdentifier
        return store.calendars(for: .reminder).map {
            ["name": $0.title, "canAddAndChange": $0.allowsContentModifications, "usedByDefault": $0.calendarIdentifier == preferred]
        }
    }

    private func findReminder(_ arguments: [String: Any]) throws -> EKReminder {
        guard let id = Self.text(arguments["id"]), let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw Failure.badRequest("There is no reminder with that id. Read the reminders again for current ids.")
        }
        try requireWritable(reminder.calendar, what: "reminder")
        return reminder
    }

    private func reminderList(named name: String?) throws -> EKCalendar {
        guard let name = Self.text(name) else {
            guard let list = store.defaultCalendarForNewReminders() else {
                throw Failure.badRequest("The phone has no reminders list that new reminders can be added to.")
            }
            return list
        }
        let writable = store.calendars(for: .reminder).filter(\.allowsContentModifications)
        guard let match = Self.match(name, in: writable.map(\.title)) else {
            throw Failure.badRequest("There is no reminders list called \"\(name)\". The lists: \(writable.map(\.title).joined(separator: ", ")).")
        }
        return writable[match]
    }

    /// Sets or clears when a reminder is due, keeping its alert in step.
    private static func setDue(_ due: Date?, on reminder: EKReminder) {
        for alarm in reminder.alarms ?? [] { reminder.removeAlarm(alarm) }
        guard let due else {
            reminder.dueDateComponents = nil
            return
        }
        reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        // Without an alarm a dated reminder shows as due but never alerts.
        reminder.addAlarm(EKAlarm(absoluteDate: due))
    }

    @discardableResult
    func completeReminder(id: String) async throws -> Reminder {
        try await requireRemindersAccess()
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw Failure.badRequest("There is no reminder with that id. Read the reminders again for current ids.")
        }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
        return Self.reminder(reminder)
    }

    // MARK: Access

    func requireCalendarAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return
        case .notDetermined:
            guard (try? await store.requestFullAccessToEvents()) == true else { throw Failure.refused("calendar") }
        default: throw Failure.refused("calendar")
        }
    }

    func requireRemindersAccess() async throws {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return
        case .notDetermined:
            guard (try? await store.requestFullAccessToReminders()) == true else { throw Failure.refused("reminders") }
        default: throw Failure.refused("reminders")
        }
    }

    // MARK: Conversion

    private static func event(_ event: EKEvent) -> Event {
        Event(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            allDay: event.isAllDay,
            location: event.location.flatMap { $0.isEmpty ? nil : $0 },
            calendar: event.calendar?.title ?? "",
            repeats: event.hasRecurrenceRules,
            color: event.calendar?.cgColor.flatMap(Self.hex)
        )
    }

    nonisolated private static func reminder(_ reminder: EKReminder) -> Reminder {
        Reminder(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "Untitled",
            due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
            list: reminder.calendar?.title ?? ""
        )
    }

    /// A colour as #RRGGBB, for passing as a field. Pure.
    nonisolated static func hex(_ color: CGColor) -> String? {
        guard let rgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let parts = rgb.components, parts.count >= 3
        else { return nil }
        let byte = { (value: CGFloat) in Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(parts[0]), byte(parts[1]), byte(parts[2]))
    }

    private static func json(_ event: Event) -> [String: Any] {
        var fields: [String: Any] = [
            "id": event.id,
            "title": event.title,
            "start": timestamp(event.start),
            "end": timestamp(event.end),
            "allDay": event.allDay,
            "calendar": event.calendar,
        ]
        if let location = event.location { fields["location"] = location }
        if event.repeats { fields["repeats"] = true }
        return fields
    }

    private static func json(_ reminder: Reminder) -> [String: Any] {
        var fields: [String: Any] = ["id": reminder.id, "title": reminder.title, "list": reminder.list]
        if let due = reminder.due { fields["due"] = timestamp(due) }
        return fields
    }

    private static func json(_ entry: AlarmCenter.Entry) -> [String: Any] {
        var fields: [String: Any] = [
            "id": entry.id.uuidString,
            "kind": entry.kind.rawValue,
            "ringsAt": timestamp(entry.firesAt),
            "ringsAs": entry.delivery.rawValue,
            "secondsLeft": max(0, Int(entry.firesAt.timeIntervalSinceNow.rounded())),
        ]
        if !entry.label.isEmpty { fields["label"] = entry.label }
        return fields
    }

    /// Local time with its UTC offset, so the model reads times the way the person lives them.
    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    /// Accepts a full ISO 8601 timestamp, with or without fractional seconds, or a bare date.
    nonisolated static func date(_ value: Any?, named name: String) throws -> Date {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
            throw Failure.badRequest("\(name) is required, as an ISO 8601 date and time with a UTC offset.")
        }
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime],
            [.withInternetDateTime, .withFractionalSeconds],
        ] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = .current
        if let date = formatter.date(from: text) { return date }
        throw Failure.badRequest("\(name) \"\(text)\" isn't a date I can read. Use ISO 8601 with a UTC offset, like 2026-11-15T15:00:00-06:00.")
    }
}
