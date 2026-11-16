import AlarmKit
import Foundation
import Observation
import SwiftUI
import UserNotifications
import os

/// AlarmKit wants a metadata type; Mote keeps what it needs in `AlarmCenter.Entry` instead.
nonisolated struct MoteAlarmMetadata: AlarmMetadata {}

/// Timers and alarms, rung by the system the way the Clock app's are: over
/// silent mode and Focus, on the lock screen, with the app closed.
///
/// A timer and an alarm are the same thing here, a ring at one moment, and
/// differ only in how they were asked for ("in ten minutes" or "at seven") and
/// how they are shown. Permission is requested the first time one is set.
///
/// If the person doesn't allow alarms, the ring is delivered as an ordinary
/// notification instead: quieter (it respects silent mode and Focus), but a
/// timer that arrives softly is better than one that never does.
@MainActor
@Observable
final class AlarmCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlarmCenter()

    enum Kind: String, Codable {
        case timer, alarm
    }

    /// How the ring reaches the person.
    enum Delivery: String, Codable {
        /// A system alarm: rings over silent mode and Focus.
        case alarm
        /// A notification: used when alarms aren't allowed.
        case notification
    }

    struct Entry: Codable, Identifiable, Equatable {
        var id: UUID
        var kind: Kind
        var label: String
        var firesAt: Date
        var delivery: Delivery = .alarm

        /// What to call it when it has no name of its own.
        var title: String {
            label.isEmpty ? (kind == .timer ? "Timer" : "Alarm") : label
        }
    }

    /// What a request to set one comes down to, once checked.
    struct Plan: Equatable {
        var kind: Kind
        var label: String
        var firesAt: Date
    }

    enum Failure: LocalizedError, Equatable {
        case refused
        case badRequest(String)
        case notFound
        case tooMany
        case unavailable

        var errorDescription: String? {
            switch self {
            case .refused:
                "The person has not allowed Mote to set alarms or to send notifications, so nothing could be set. They can allow either in the Settings app, under Mote."
            case .badRequest(let detail): detail
            case .notFound: "There is no timer or alarm with that id."
            case .unavailable: "The phone couldn't set up alarms for Mote just now."
            case .tooMany: "The phone won't take any more alarms from Mote until some have gone off or been cancelled."
            }
        }
    }

    /// Everything still to ring, soonest first.
    private(set) var entries: [Entry] = []

    /// The running timer that ends soonest, for the countdown under the orb.
    var nextTimer: Entry? {
        entries.first { $0.kind == .timer }
    }

    private static let storageKey = "alarmCenter.entries"
    private static let longestTimer: TimeInterval = 24 * 3_600
    private static let furthestAlarm: TimeInterval = 366 * 86_400
    private var sweep: Task<Void, Never>?
    private let log = Logger(subsystem: "com.gsv.mote", category: "alarms")

    private override init() {
        super.init()
        // So a timer that ends while Mote is open still shows and sounds.
        UNUserNotificationCenter.current().delegate = self
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = stored
        }
        refresh()
    }

    // MARK: Rules (pure, so they can be tested)

    /// Checks a request from the model. A timer gives `seconds`; an alarm
    /// gives `at`, a moment already parsed by the caller.
    static func plan(kind: Kind, seconds: Double?, at: Date?, label: String?, now: Date) throws -> Plan {
        let name = String((label ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        switch kind {
        case .timer:
            guard let seconds, seconds.isFinite, seconds >= 1 else {
                throw Failure.badRequest("A timer needs its length in seconds, at least one.")
            }
            guard seconds <= longestTimer else {
                throw Failure.badRequest("A timer can run for a day at most. For longer, set an alarm for the time it should ring.")
            }
            return Plan(kind: .timer, label: name, firesAt: now.addingTimeInterval(seconds.rounded()))
        case .alarm:
            guard let at else { throw Failure.badRequest("An alarm needs the moment it should ring.") }
            guard at > now.addingTimeInterval(5) else {
                throw Failure.badRequest("That moment has already passed. Check the day, and whether it was morning or evening.")
            }
            guard at < now.addingTimeInterval(furthestAlarm) else {
                throw Failure.badRequest("An alarm can be at most a year away.")
            }
            return Plan(kind: .alarm, label: name, firesAt: at)
        }
    }

    /// What survives a tidy-up: not yet rung, soonest first.
    static func pending(_ entries: [Entry], now: Date) -> [Entry] {
        entries.filter { $0.firesAt > now }.sorted { $0.firesAt < $1.firesAt }
    }

    // MARK: Setting and cancelling

    func set(_ plan: Plan) async throws -> Entry {
        var entry = Entry(id: UUID(), kind: plan.kind, label: plan.label, firesAt: plan.firesAt)
        do {
            try await requireAlarmAccess()
            try await scheduleAlarm(entry)
        } catch let failure as Failure where failure == .refused || failure == .unavailable {
            entry.delivery = .notification
            try await scheduleNotification(entry)
        }
        entries.append(entry)
        refresh()
        if entry.kind == .timer {
            await LiveActivityCenter.shared.showTimer(id: entry.id, title: entry.title, startsAt: .now, endsAt: entry.firesAt)
        }
        return entry
    }

    private func scheduleAlarm(_ entry: Entry) async throws {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(String.LocalizationValue(entry.title)),
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
        )
        let attributes = AlarmAttributes<MoteAlarmMetadata>(presentation: AlarmPresentation(alert: alert), tintColor: .accentColor)
        do {
            _ = try await AlarmManager.shared.schedule(
                id: entry.id,
                configuration: .alarm(
                    schedule: .fixed(entry.firesAt),
                    attributes: attributes,
                    // Stopping a ringing timer also clears its countdown from the lock screen.
                    stopIntent: entry.kind == .timer ? TimerStoppedIntent(timerID: entry.id) : nil
                )
            )
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw Failure.tooMany
        } catch {
            log.error("alarm schedule failed: \(String(describing: error), privacy: .public)")
            throw Failure.unavailable
        }
    }

    private func scheduleNotification(_ entry: Entry) async throws {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { throw Failure.refused }

        let content = UNMutableNotificationContent()
        content.title = entry.title
        content.body = entry.kind == .timer ? "Your timer is done." : "It's time."
        content.sound = .defaultRingtone
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(entry.firesAt.timeIntervalSinceNow, 1), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: trigger))
        } catch {
            log.error("notification schedule failed: \(String(describing: error), privacy: .public)")
            throw Failure.unavailable
        }
    }

    /// Cancels one, and returns it.
    @discardableResult
    func cancel(id: UUID) throws -> Entry {
        guard let entry = entries.first(where: { $0.id == id }) else { throw Failure.notFound }
        switch entry.delivery {
        case .alarm:
            do {
                try AlarmManager.shared.cancel(id: id)
            } catch {
                // Already gone from the system's side; forgetting it is still right.
                log.debug("cancel: \(error.localizedDescription, privacy: .public)")
            }
        case .notification:
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        }
        entries.removeAll { $0.id == id }
        refresh()
        return entry
    }

    /// Drops whatever has rung, saves, and arranges to do so again when the next one rings.
    func refresh() {
        entries = Self.pending(entries, now: .now)
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        // A timer that has rung or been cancelled shouldn't keep a countdown showing.
        let running = Set(entries.filter { $0.kind == .timer }.map(\.id))
        Task { await LiveActivityCenter.shared.endTimers(except: running) }
        sweep?.cancel()
        guard let next = entries.first else { return }
        sweep = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.firesAt.timeIntervalSinceNow, 0) + 0.2))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Shows whichever permission prompts setting a timer or alarm will need,
    /// ahead of setting it. The answers are read again when it is set.
    func prepare() async {
        if (try? await requireAlarmAccess()) == nil {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    private func requireAlarmAccess() async throws {
        switch AlarmManager.shared.authorizationState {
        case .authorized:
            return
        case .denied:
            log.debug("alarm permission was denied earlier")
            throw Failure.refused
        case .notDetermined:
            let answer: AlarmManager.AuthorizationState
            do {
                answer = try await AlarmManager.shared.requestAuthorization()
            } catch {
                log.error("alarm permission request failed: \(String(describing: error), privacy: .public)")
                throw Failure.unavailable
            }
            guard answer == .authorized else { throw Failure.refused }
        @unknown default:
            throw Failure.refused
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// A notification was tapped. A routine's carries what Mote should now do.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let title = info[RoutineCenter.titleKey] as? String, let prompt = info[RoutineCenter.promptKey] as? String else { return }
        await MainActor.run { RoutineCenter.shared.tapped(title: title, prompt: prompt) }
    }
}
