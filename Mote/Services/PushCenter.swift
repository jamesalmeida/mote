import Foundation
import UIKit
import os

/// This device's side of push notifications.
///
/// Two things come of it. The server learns where to send a routine's answer,
/// so a routine can run by itself instead of waiting to be tapped. And when a
/// routine running on the server needs something only the phone has (the
/// calendar, reminders), the server nudges the app awake with a silent push,
/// and for a few seconds the app answers those requests in the background.
@MainActor
final class PushCenter {
    static let shared = PushCenter()

    private let backend = MoteBackend()
    private let log = Logger(subsystem: "com.gsv.mote", category: "push")
    /// The address Apple gave this device, as the server wants it.
    private var address: String?
    /// The address the server has been told in this launch.
    private var told: String?
    private var telling = false

    /// The longest the app stays awake for a nudge. The system allows about thirty seconds.
    static let longestAwake: TimeInterval = 25
    /// It stays at least this long, for requests still on their way.
    static let shortestAwake: TimeInterval = 10
    /// After that, it goes back to sleep once the phone has been asked nothing for this long.
    static let quietEnough: TimeInterval = 6

    private init() {}

    func registered(_ token: Data) {
        address = Self.hex(token)
        check()
    }

    /// Tells the server the address, if it hasn't been told. Called again
    /// each time the app comes forward, in case the first try had no connection.
    func check() {
        guard !telling, let address, address != told else { return }
        telling = true
        Task {
            defer { telling = false }
            do {
                _ = try await backend.registerPush(address: address, sandbox: Self.usesSandbox)
                told = address
                // The server can deliver routines now; hand them over.
                RoutineCenter.shared.sync()
            } catch {
                log.error("push address not registered: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// A push arrived that the person doesn't see. If it is the server's
    /// nudge, stay awake answering the phone's queue for a little while.
    func woken(by userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard userInfo["mote"] as? String == "wake" else { return .noData }
        // In front, the queue is already being answered.
        guard UIApplication.shared.applicationState != .active else { return .noData }
        Breadcrumbs.shared.note("push: woken to help a routine")
        let bridge = PhoneBridge.shared
        bridge.start()
        let began = Date()
        while !Self.canSleep(awakeFor: Date().timeIntervalSince(began), quietFor: Date().timeIntervalSince(bridge.lastAsked), busy: bridge.busy) {
            try? await Task.sleep(for: .milliseconds(500))
        }
        return .newData
    }

    /// Whether a nudged app has done what it was woken for. Pure.
    nonisolated static func canSleep(awakeFor: TimeInterval, quietFor: TimeInterval, busy: Bool) -> Bool {
        if awakeFor >= longestAwake { return true }
        if awakeFor < shortestAwake || busy { return false }
        return quietFor >= quietEnough
    }

    nonisolated static func hex(_ token: Data) -> String {
        token.map { String(format: "%02x", $0) }.joined()
    }

    /// Apple runs two push services, and an address from one is unknown to
    /// the other. Builds installed by Xcode get theirs from the sandbox;
    /// TestFlight and the App Store use the live one.
    nonisolated static var usesSandbox: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        // Only a build installed for development carries its provisioning profile, which says which service it uses.
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let profile = try? String(contentsOf: url, encoding: .isoLatin1)
        else { return false }
        return profileUsesSandbox(profile)
        #endif
    }

    /// Reads which push service a provisioning profile names. Pure.
    nonisolated static func profileUsesSandbox(_ profile: String) -> Bool {
        guard let key = profile.range(of: "<key>aps-environment</key>"),
              let open = profile.range(of: "<string>", range: key.upperBound..<profile.endIndex),
              let close = profile.range(of: "</string>", range: open.upperBound..<profile.endIndex)
        else { return false }
        return profile[open.upperBound..<close.lowerBound] == "development"
    }
}
