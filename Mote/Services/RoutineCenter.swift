import Foundation
import Observation
import UserNotifications
import os

/// Things Mote does for the person at a set time: a morning briefing, the
/// score at six.
///
/// A routine is a title, a schedule and a prompt, which is the instruction
/// Mote gave itself when the routine was made. At the time, the phone shows a
/// notification; when the person taps it, Mote opens and is handed the prompt
/// as if they had just said it. Nothing runs until they tap: the work needs
/// the model, and nothing here can reach it while the app is closed.
///
/// The notification carries the title and prompt itself, so a tap still works
/// after the routine has been changed or removed.
@MainActor
@Observable
final class RoutineCenter {
    static let shared = RoutineCenter()

    struct Routine: Codable, Identifiable, Equatable {
        var key: String
        var title: String
        var prompt: String
        /// Repeating: minutes after midnight, on the phone's clock.
        var minuteOfDay: Int?
        /// Repeating: which days, 1 for Sunday to 7 as `Calendar` counts them. Empty means every day.
        var weekdays: [Int] = []
        /// Happens once, at this moment, instead of repeating.
        var at: Date?

        var id: String { key }
    }

    /// A routine the person has just tapped, waiting to be said to Mote.
    struct Due: Equatable, Identifiable {
        let id = UUID()
        var title: String
        var prompt: String
    }

    enum Failure: LocalizedError, Equatable {
        case refused
        case badRequest(String)
        case notFound
        case unavailable

        var errorDescription: String? {
            switch self {
            case .refused:
                "The person has not allowed Mote to send notifications, which is how a routine reaches them. They can allow it in the Settings app, under Mote."
            case .badRequest(let detail): detail
            case .notFound: "There is no routine with that key."
            case .unavailable: "The phone couldn't schedule that just now."
            }
        }
    }

    private(set) var routines: [Routine] = []
    /// Set when a routine's notification is tapped; the canvas hands it to the conversation.
    private(set) var due: Due?

    static let maxRoutines = 20
    /// The phone keeps 64 scheduled notifications for an app; timers and alarms may need some.
    static let maxNotifications = 40
    static let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    static let titleKey = "routineTitle"
    static let promptKey = "routinePrompt"
    private static let storageKey = "routineCenter.routines"
    private let log = Logger(subsystem: "com.gsv.mote", category: "routines")

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([Routine].self, from: data) {
            routines = stored
        }
        refresh()
    }

    // MARK: Rules (pure, so they can be tested)

    /// Checks a request from the model and turns it into a routine.
    nonisolated static func plan(_ arguments: [String: Any], now: Date) throws -> Routine {
        func words(_ name: String, limit: Int) -> String {
            String(((arguments[name] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        }
        let key = words("key", limit: 60)
        let title = words("title", limit: 60)
        let prompt = words("prompt", limit: 1_000)
        guard !key.isEmpty else { throw Failure.badRequest("A routine needs a key.") }
        guard !title.isEmpty else { throw Failure.badRequest("A routine needs a title for its notification.") }
        guard !prompt.isEmpty else { throw Failure.badRequest("A routine needs a prompt: what you should do when it fires.") }

        let once = words("at", limit: 40)
        if !once.isEmpty {
            let at = try PhoneTools.date(once, named: "at")
            guard at > now.addingTimeInterval(5) else {
                throw Failure.badRequest("That moment has already passed. Check the day, and whether it was morning or evening.")
            }
            guard at < now.addingTimeInterval(366 * 86_400) else { throw Failure.badRequest("A routine can be at most a year away.") }
            return Routine(key: key, title: title, prompt: prompt, at: at)
        }

        let time = words("time", limit: 5).split(separator: ":").map { Int($0) }
        guard time.count == 2, let hour = time[0], let minute = time[1], (0...23).contains(hour), (0...59).contains(minute) else {
            throw Failure.badRequest("A routine needs either time as 24-hour HH:mm for one that repeats, or at for one that happens once.")
        }
        let named = (arguments["days"] as? [Any] ?? []).compactMap { $0 as? String }.map { $0.lowercased() }
        if let unknown = named.first(where: { !dayNames.contains($0) }) {
            throw Failure.badRequest("\"\(unknown)\" is not a day. Use mon, tue, wed, thu, fri, sat or sun.")
        }
        let weekdays = Set(named.compactMap { dayNames.firstIndex(of: $0) }.map { $0 + 1 })
        // All seven is the same as every day, and needs one notification instead of seven.
        return Routine(
            key: key, title: title, prompt: prompt, minuteOfDay: hour * 60 + minute,
            weekdays: weekdays.count == 7 ? [] : weekdays.sorted()
        )
    }

    /// The moments the phone is asked to notify at: one per chosen day, or one a day, or the single moment.
    nonisolated static func triggers(for routine: Routine, calendar: Calendar) -> [DateComponents] {
        if let at = routine.at {
            return [calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)]
        }
        guard let minuteOfDay = routine.minuteOfDay else { return [] }
        let time = DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60)
        if routine.weekdays.isEmpty { return [time] }
        return routine.weekdays.map { weekday in
            var components = time
            components.weekday = weekday
            return components
        }
    }

    /// When it next fires after `moment`, or nil for a one-off that has passed.
    nonisolated static func next(_ routine: Routine, after moment: Date, calendar: Calendar) -> Date? {
        if let at = routine.at { return at > moment ? at : nil }
        return triggers(for: routine, calendar: calendar)
            .compactMap { calendar.nextDate(after: moment, matching: $0, matchingPolicy: .nextTime) }
            .min()
    }

    /// What survives a tidy-up: everything that repeats, and one-offs still to come.
    nonisolated static func pending(_ routines: [Routine], now: Date) -> [Routine] {
        routines.filter { $0.at.map { $0 > now } ?? true }
    }

    /// What Mote is told when a routine fires. The server's instructions say what the first word means.
    nonisolated static func message(title: String, prompt: String) -> String {
        "Routine: \(title). \(prompt)"
    }

    nonisolated static func json(_ routine: Routine, now: Date, calendar: Calendar) -> [String: Any] {
        var out: [String: Any] = ["key": routine.key, "title": routine.title, "prompt": routine.prompt]
        if let minuteOfDay = routine.minuteOfDay {
            out["time"] = String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
            out["days"] = routine.weekdays.isEmpty ? "every day" : routine.weekdays.map { dayNames[$0 - 1] }.joined(separator: ", ")
        } else {
            out["once"] = true
        }
        if let next = next(routine, after: now, calendar: calendar) {
            out["nextAt"] = ISO8601DateFormatter.string(from: next, timeZone: calendar.timeZone, formatOptions: [.withInternetDateTime])
        }
        return out
    }

    // MARK: Setting and removing

    /// Asks to send notifications, if that hasn't been answered yet.
    func prepare() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Adds a routine, or replaces the one with the same key.
    func set(_ routine: Routine) async throws -> Routine {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { throw Failure.refused }

        var others = routines.filter { $0.key != routine.key }
        guard others.count < Self.maxRoutines else {
            throw Failure.badRequest("There can be \(Self.maxRoutines) routines at most. Remove one first.")
        }
        let triggers = Self.triggers(for: routine, calendar: .current)
        let used = others.reduce(0) { $0 + Self.triggers(for: $1, calendar: .current).count }
        guard used + triggers.count <= Self.maxNotifications else {
            throw Failure.badRequest("The phone can't hold that many scheduled notifications. Remove a routine, or have this one run every day instead of on chosen days.")
        }

        center.removePendingNotificationRequests(withIdentifiers: Self.identifiers(for: routine.key))
        let content = UNMutableNotificationContent()
        content.title = routine.title
        content.body = "Tap and Mote will tell you."
        content.sound = .default
        content.userInfo = [Self.titleKey: routine.title, Self.promptKey: routine.prompt]
        for (index, when) in triggers.enumerated() {
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: routine.at == nil)
            log.debug("routine \(routine.key, privacy: .public) notifies next at \(String(describing: trigger.nextTriggerDate()), privacy: .public)")
            do {
                try await center.add(UNNotificationRequest(identifier: "routine.\(routine.key).\(index)", content: content, trigger: trigger))
            } catch {
                log.error("routine not scheduled: \(String(describing: error), privacy: .public)")
                center.removePendingNotificationRequests(withIdentifiers: Self.identifiers(for: routine.key))
                throw Failure.unavailable
            }
        }
        others.append(routine)
        routines = others
        save()
        return routine
    }

    @discardableResult
    func remove(key: String) throws -> Routine {
        guard let routine = routines.first(where: { $0.key == key }) else { throw Failure.notFound }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.identifiers(for: key))
        routines.removeAll { $0.key == key }
        save()
        return routine
    }

    /// Drops one-offs whose moment has gone.
    func refresh() {
        let kept = Self.pending(routines, now: .now)
        guard kept != routines else { return }
        routines = kept
        save()
    }

    // MARK: Firing

    /// The person tapped a routine's notification.
    func tapped(title: String, prompt: String) {
        log.debug("routine tapped: \(title, privacy: .public)")
        due = Due(title: title, prompt: prompt)
    }

    /// Hands over the tapped routine, once.
    func takeDue() -> Due? {
        defer { due = nil }
        return due
    }

    /// Every identifier a routine's notifications can have: one per day at most.
    private static func identifiers(for key: String) -> [String] {
        (0..<7).map { "routine.\(key).\($0)" }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(routines) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
