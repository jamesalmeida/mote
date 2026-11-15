import Foundation
import ImageIO

/// Messages between the app and its screen-broadcast extension.
///
/// They are separate processes with no shared container, so they talk with
/// system-wide notifications, which carry a name and nothing else. Anything
/// with content (the id of an uploaded frame) goes through the shared
/// Keychain group instead; see `ScreenFrameStore`.
enum ScreenSignal: String, CaseIterable {
    /// Extension → app: the broadcast is running. Also the answer to `ping`.
    case started = "com.gsv.mote.screen.started"
    /// Extension → app: the broadcast has ended.
    case stopped = "com.gsv.mote.screen.stopped"
    /// App → extension: send what the screen looks like right now.
    case frameWanted = "com.gsv.mote.screen.frame-wanted"
    /// Extension → app: the frame asked for has been dealt with (see `ScreenFrameStore` for whether it worked).
    case frameReady = "com.gsv.mote.screen.frame-ready"
    /// App → extension: are you running?
    case ping = "com.gsv.mote.screen.ping"
    /// App → extension: end the broadcast.
    case stopWanted = "com.gsv.mote.screen.stop-wanted"

    func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(rawValue as CFString), nil, nil, true
        )
    }
}

/// Listens for some of those messages for as long as it is kept alive.
final class ScreenSignalObserver {
    private let handler: (ScreenSignal) -> Void
    private let signals: [ScreenSignal]

    init(_ signals: [ScreenSignal], handler: @escaping (ScreenSignal) -> Void) {
        self.signals = signals
        self.handler = handler
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for signal in signals {
            CFNotificationCenterAddObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, name, _, _ in
                    guard let observer, let name, let signal = ScreenSignal(rawValue: name.rawValue as String) else { return }
                    Unmanaged<ScreenSignalObserver>.fromOpaque(observer).takeUnretainedValue().handler(signal)
                },
                signal.rawValue as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}

/// Where the extension leaves word of the frame it just uploaded, for the app
/// to pick up: a tiny record in the Keychain group the two share.
enum ScreenFrameStore {
    struct Record: Codable, Equatable {
        /// The attachment id the server gave the frame.
        var id: String
        /// When it was uploaded, in seconds since 1970.
        var at: Double
        /// The frame as the system delivered it, for the event log: "1668x2388 turned 8".
        var shape: String?
    }

    private static let service = "com.gsv.mote.screen"
    private static let account = "latest-frame"

    static func save(_ record: Record?) {
        var query = baseQuery
        SecItemDelete(query as CFDictionary)
        guard let record, let data = try? JSONEncoder().encode(record) else { return }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load() -> Record? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    /// The record to use for a frame asked for at `asked`, if it is that
    /// frame: one left over from an earlier request must not be mistaken for it.
    static func fresh(_ record: Record?, askedAt asked: Double) -> Record? {
        guard let record, record.at >= asked - 0.5 else { return nil }
        return record
    }

    private static var baseQuery: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = InstallIdentity.accessGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}

/// Which way to turn a frame so it reads the right way up.
///
/// The system always delivers the screen in the device's upright shape and
/// attaches a note of how it is being held. That note is the direction the
/// device was turned, which is the opposite of the turn that undoes it: a
/// frame noted `.left` is put right by treating it as `.right`. Applying the
/// note as written sends a sideways screen out upside down.
enum ScreenFrameTurn {
    static func upright(_ noted: CGImagePropertyOrientation) -> CGImagePropertyOrientation {
        switch noted {
        case .left: .right
        case .right: .left
        case .leftMirrored: .rightMirrored
        case .rightMirrored: .leftMirrored
        default: noted
        }
    }
}
