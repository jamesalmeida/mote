import ActivityKit
import AppIntents
import Foundation
import UIKit
import os

/// Starts, updates and ends Mote's Live Activities: the countdown of a
/// running timer, and anything the person asks to keep on their lock screen.
///
/// The system only lets an app start an activity while it is in front, and
/// keeps one for at most eight hours. Activities are found again by key, so
/// asking for the same one twice updates it instead of adding a second.
@MainActor
final class LiveActivityCenter {
    static let shared = LiveActivityCenter()

    typealias State = MoteActivityAttributes.ContentState

    enum Failure: LocalizedError, Equatable {
        case off
        case badRequest(String)
        case notFound(String)
        case tooMany
        case refusedBySystem

        var errorDescription: String? {
            switch self {
            case .off:
                "Live Activities are turned off for Mote. The person can turn them on in the Settings app, under Mote."
            case .badRequest(let detail): detail
            case .notFound(let key): "There is no Live Activity called \"\(key)\"."
            case .tooMany:
                "There are already \(LiveActivityCenter.maxAsked) Live Activities from Mote. End one first."
            case .refusedBySystem: "The phone wouldn't start a Live Activity just now."
            }
        }
    }

    /// How many the person can have asked for at once, not counting timers.
    nonisolated static let maxAsked = 3
    /// The system ends an activity after eight hours; a countdown past that would never finish.
    nonisolated static let longest: TimeInterval = 8 * 3_600
    private static let keyPattern = /^[a-z][a-z0-9_]{0,39}$/
    private let log = Logger(subsystem: "com.gsv.mote", category: "activities")

    // MARK: Rules (pure, so they can be tested)

    /// Turns a request from the model into the state to show. Fields left
    /// out keep what `existing` had, so "now it's four of ten" only has to
    /// send the progress; an empty string clears a text field.
    static func state(
        from arguments: [String: Any],
        existing: State?,
        now: Date,
        iconExists: (String) -> Bool = { UIImage(systemName: $0) != nil }
    ) throws -> State {
        var state = existing ?? State(title: "")

        if let title = arguments["title"] as? String {
            state.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        }
        guard !state.title.isEmpty else { throw Failure.badRequest("A Live Activity needs a title: a few words.") }

        if let detail = arguments["detail"] as? String {
            let text = String(detail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            state.detail = text.isEmpty ? nil : text
        }
        if let icon = arguments["icon"] as? String {
            let name = icon.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                state.icon = nil
            } else if iconExists(name) {
                state.icon = name
            } else {
                throw Failure.badRequest("\"\(name)\" is not an SF Symbol on this phone. Try a common one, like airplane, cart, figure.run or flag.")
            }
        }

        if let text = arguments["countsDownTo"] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            let end = try PhoneTools.date(text, named: "countsDownTo")
            guard end > now.addingTimeInterval(5) else {
                throw Failure.badRequest("countsDownTo has already passed. Check the day, and whether it was morning or evening.")
            }
            guard end <= now.addingTimeInterval(longest) else {
                throw Failure.badRequest("A Live Activity lasts eight hours at most, so it can't count down to something further away. Set an alarm for it instead.")
            }
            state.startsAt = now
            state.endsAt = end
            state.progress = nil
        } else if arguments["countsDownTo"] is String {
            state.startsAt = nil
            state.endsAt = nil
        }

        if let percent = (arguments["percent"] as? NSNumber)?.doubleValue {
            guard percent.isFinite, (0...100).contains(percent) else {
                throw Failure.badRequest("percent is how far along it is, from 0 to 100.")
            }
            state.progress = percent / 100
            state.startsAt = nil
            state.endsAt = nil
        }
        return state
    }

    static func checkKey(_ value: Any?) throws -> String {
        guard let key = (value as? String)?.trimmingCharacters(in: .whitespaces), key.wholeMatch(of: keyPattern) != nil else {
            throw Failure.badRequest("key must start with a lowercase letter and use only lowercase letters, digits and underscores, e.g. flight.")
        }
        guard !key.hasPrefix("timer") else {
            throw Failure.badRequest("Keys starting with \"timer\" belong to timers; use start_timer for those, or pick another key.")
        }
        return key
    }

    // MARK: Activities the person asked for

    /// Creates the activity with this key, or updates it. Returns what is now showing.
    func set(_ arguments: [String: Any]) async throws -> [String: Any] {
        let key = try Self.checkKey(arguments["key"])
        let existing = activity(key)
        let state = try Self.state(from: arguments, existing: existing?.content.state, now: .now)
        if existing == nil, asked.count >= Self.maxAsked { throw Failure.tooMany }
        try await show(key: key, state: state)
        return Self.json(key: key, state: state)
    }

    func end(_ arguments: [String: Any]) async throws -> [String: Any] {
        let key = try Self.checkKey(arguments["key"])
        guard let activity = activity(key) else { throw Failure.notFound(key) }
        await activity.end(nil, dismissalPolicy: .immediate)
        return ["ended": key]
    }

    func list() -> [[String: Any]] {
        asked.map { Self.json(key: $0.attributes.key, state: $0.content.state) }
    }

    // MARK: Timers

    /// Shows a running timer's countdown. Never fails the timer: a timer
    /// without a Live Activity still rings.
    func showTimer(id: UUID, title: String, startsAt: Date, endsAt: Date) async {
        guard endsAt.timeIntervalSince(startsAt) <= Self.longest else { return }
        let state = State(title: title, icon: "timer", startsAt: startsAt, endsAt: endsAt)
        do {
            try await show(key: Self.timerKey(id), state: state)
        } catch {
            log.debug("no live activity for timer: \(String(describing: error), privacy: .public)")
        }
    }

    func endTimer(id: UUID) async {
        await activity(Self.timerKey(id))?.end(nil, dismissalPolicy: .immediate)
    }

    /// Ends the activity of every timer that is no longer running: it rang,
    /// or was cancelled while the app was closed.
    func endTimers(except running: Set<UUID>) async {
        let keep = Set(running.map(Self.timerKey))
        for activity in live where activity.attributes.isTimer && !keep.contains(activity.attributes.key) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func timerKey(_ id: UUID) -> String {
        MoteActivityAttributes.timerPrefix + id.uuidString
    }

    // MARK: Plumbing

    private var live: [Activity<MoteActivityAttributes>] {
        Activity<MoteActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    private var asked: [Activity<MoteActivityAttributes>] {
        live.filter { !$0.attributes.isTimer }
    }

    private func activity(_ key: String) -> Activity<MoteActivityAttributes>? {
        live.first { $0.attributes.key == key }
    }

    private func show(key: String, state: State) async throws {
        // Marked stale when a countdown runs out, so it redraws as "Done".
        let content = ActivityContent(state: state, staleDate: state.endsAt)
        if let existing = activity(key) {
            await existing.update(content)
            log.debug("updated live activity \(key, privacy: .public)")
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw Failure.off }
        do {
            let started = try Activity.request(attributes: MoteActivityAttributes(key: key), content: content, pushType: nil)
            log.debug("started live activity \(key, privacy: .public) (\(started.id, privacy: .public))")
        } catch {
            log.error("live activity request failed: \(String(describing: error), privacy: .public)")
            throw Failure.refusedBySystem
        }
    }

    private static func json(key: String, state: State) -> [String: Any] {
        var fields: [String: Any] = ["key": key, "title": state.title]
        if let detail = state.detail { fields["detail"] = detail }
        if let icon = state.icon { fields["icon"] = icon }
        if let end = state.endsAt {
            fields["countsDownTo"] = PhoneTools.timestamp(end)
            fields["secondsLeft"] = max(0, Int(end.timeIntervalSinceNow.rounded()))
        }
        if let progress = state.progress { fields["percent"] = Int((progress * 100).rounded()) }
        return fields
    }
}

/// Runs when the person taps Stop on a ringing timer, with the app closed:
/// takes the finished countdown off the lock screen.
struct TimerStoppedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Timer"
    static let isDiscoverable = false

    @Parameter(title: "Timer")
    var timerID: String

    init() {}

    init(timerID: UUID) {
        self.timerID = timerID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: timerID) {
            await LiveActivityCenter.shared.endTimer(id: id)
        }
        return .result()
    }
}
