import ActivityKit
import AlarmKit
import AVFoundation
import CoreLocation
import EventKit
import Observation
import Speech
import UIKit
import UserNotifications

/// Every kind of access Mote asks the phone for, and where each one stands.
/// iOS lets an app ask once; after that only the Settings app can change the
/// answer, so `request` asks when it can and otherwise opens Settings.
@MainActor
@Observable
final class PermissionCenter {
    static let shared = PermissionCenter()

    enum State: String {
        case allowed, limited, off, notAsked

        /// How a list shows it.
        var words: String {
            switch self {
            case .allowed: "Allowed"
            case .limited: "Partly allowed"
            case .off: "Off. Change it in Settings"
            case .notAsked: "Not asked yet"
            }
        }
    }

    struct Permission: Identifiable, Equatable {
        let id: String
        let title: String
        let icon: String
        var state: State
    }

    /// In the order a person would think of them.
    private(set) var entries: [Permission] = [
        .init(id: "calendar", title: "Calendar", icon: "calendar", state: .notAsked),
        .init(id: "reminders", title: "Reminders", icon: "checklist", state: .notAsked),
        .init(id: "location", title: "Location", icon: "location", state: .notAsked),
        .init(id: "notifications", title: "Notifications", icon: "bell", state: .notAsked),
        .init(id: "alarms", title: "Alarms and timers", icon: "alarm", state: .notAsked),
        .init(id: "microphone", title: "Microphone", icon: "mic", state: .notAsked),
        .init(id: "speech", title: "Speech recognition", icon: "waveform", state: .notAsked),
        .init(id: "camera", title: "Camera", icon: "camera", state: .notAsked),
        .init(id: "liveActivities", title: "Live Activities", icon: "platter.filled.bottom.iphone", state: .notAsked),
    ]

    private init() {}

    /// Reads every state again. Called when the app comes to the front, since
    /// the person may have just changed one in Settings.
    func refresh() async {
        var fresh = entries
        for index in fresh.indices { fresh[index].state = await state(of: fresh[index].id) }
        if fresh != entries { entries = fresh }
    }

    /// Asks for `id` if it hasn't been asked; otherwise opens Mote's page in Settings.
    func request(_ id: String) async {
        let current = await state(of: id)
        guard current == .notAsked else {
            if let settings = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(settings) }
            return
        }
        switch id {
        case "calendar": try? await PhoneTools.shared.requireCalendarAccess()
        case "reminders": try? await PhoneTools.shared.requireRemindersAccess()
        case "location": try? await LocationFinder.shared.prepare()
        case "notifications": _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        case "alarms": _ = try? await AlarmManager.shared.requestAuthorization()
        case "microphone": _ = await AVAudioApplication.requestRecordPermission()
        case "speech":
            await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { _ in done.resume() } }
        case "camera": _ = await AVCaptureDevice.requestAccess(for: .video)
        default: break
        }
        await refresh()
    }

    /// The list for the model: each one's name and state.
    func list() async -> [[String: Any]] {
        await refresh()
        return entries.map { ["id": $0.id, "name": $0.title, "state": $0.state.rawValue] }
    }

    private func state(of id: String) async -> State {
        switch id {
        case "calendar": return Self.state(EKEventStore.authorizationStatus(for: .event))
        case "reminders": return Self.state(EKEventStore.authorizationStatus(for: .reminder))
        case "location":
            switch CLLocationManager().authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse: return .allowed
            case .notDetermined: return .notAsked
            default: return .off
            }
        case "notifications":
            switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
            case .authorized: return .allowed
            case .provisional, .ephemeral: return .limited
            case .notDetermined: return .notAsked
            default: return .off
            }
        case "alarms":
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .off
            }
        case "microphone":
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .allowed
            case .undetermined: return .notAsked
            default: return .off
            }
        case "speech":
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .off
            }
        case "camera":
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .off
            }
        case "liveActivities":
            // Never asked for: on unless the person turned them off in Settings.
            return ActivityAuthorizationInfo().areActivitiesEnabled ? .allowed : .off
        default:
            return .off
        }
    }

    private static func state(_ status: EKAuthorizationStatus) -> State {
        switch status {
        case .fullAccess: .allowed
        case .writeOnly: .limited
        case .notDetermined: .notAsked
        default: .off
        }
    }
}
