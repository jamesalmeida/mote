import EventKit
import Foundation

/// What Mote can do on the phone itself: read and add calendar events and
/// reminders, set timers and alarms, and keep Live Activities on the lock screen. The model can only name one of these tools and pass arguments;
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

    /// Runs one tool and returns something `JSONSerialization` can encode.
    func run(tool: String, arguments: [String: Any]) async throws -> Any {
        switch tool {
        case "calendar.events":
            let from = try Self.date(arguments["from"], named: "from")
            let to = try Self.date(arguments["to"], named: "to")
            return try await events(from: from, to: to).map(Self.json)
        case "calendar.create":
            return Self.json(try await createEvent(arguments))
        case "reminders.list":
            return try await openReminders().map(Self.json)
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
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw Failure.badRequest("The phone has no calendar that new events can be added to.")
        }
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
        guard let list = store.defaultCalendarForNewReminders() else {
            throw Failure.badRequest("The phone has no reminders list that new reminders can be added to.")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        reminder.notes = (arguments["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let dueText = arguments["due"] as? String, !dueText.isEmpty {
            let due = try Self.date(dueText, named: "due")
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            // Without an alarm a dated reminder shows as due but never alerts.
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        try store.save(reminder, commit: true)
        return Self.reminder(reminder)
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
            calendar: event.calendar?.title ?? ""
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
