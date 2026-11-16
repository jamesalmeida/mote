import SwiftUI
import UIKit
import os

@main
struct MoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            CanvasView()
        }
    }
}

/// The parts of launch and push that only an app delegate is told about.
final class AppDelegate: NSObject, UIApplicationDelegate {
    private let log = Logger(subsystem: "com.gsv.mote", category: "push")

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Receives taps on notifications, so it has to exist before launch
        // finishes: a routine tapped while Mote was closed is delivered then.
        _ = AlarmCenter.shared
        // Asks Apple for this device's push address. Needs no permission:
        // that is only for showing notifications, which routines ask for.
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushCenter.shared.registered(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        log.error("no push address: \(error.localizedDescription, privacy: .public)")
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        await PushCenter.shared.woken(by: userInfo)
    }
}
