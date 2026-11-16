import Foundation
import Security

/// The secret this person's devices have in common, which is how the server
/// knows an iPhone and an iPad belong to the same person and gives both one
/// Mote: the same screen, conversation, settings, memories and connections.
///
/// It lives in the Keychain marked as synchronizable, so iCloud Keychain
/// carries it to the person's other devices (end-to-end encrypted; Apple
/// can't read it). With iCloud Keychain off it simply stays on this device,
/// and the device stays on its own. Like the install token it is a
/// credential: the server keeps only its hash, and it must never be logged.
enum PersonIdentity {
    private static let service = "com.gsv.mote.person"
    private static let account = "secret"

    /// The shared secret, made here if no device of theirs has made one yet.
    /// Read it again each time the app comes forward: if two devices each
    /// made one before iCloud had carried either across, iCloud settles on
    /// one and the value here changes.
    static func secret() -> String? {
        if let existing = read() { return existing }
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(makeSecret().utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        // Never replaced or deleted from here: a deletion would travel to their other devices too.
        SecItemAdd(attributes as CFDictionary, nil)
        // Read back rather than trusted: if one arrived from another device in the meantime, that one stands.
        return read()
    }

    private static func makeSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static var baseQuery: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: true,
        ]
        if let group = InstallIdentity.accessGroup { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    private static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let secret = String(data: data, encoding: .utf8),
              secret.count >= 32
        else { return nil }
        return secret
    }
}

/// Tells the server which person this device belongs to, once per launch and
/// again whenever the shared secret turns out to have changed.
@MainActor
final class PersonLink {
    static let shared = PersonLink()

    private let backend = MoteBackend()
    /// The secret the server has been told about in this launch.
    private var told: String?
    private var telling = false

    private init() {}

    func check() {
        guard !telling, let secret = PersonIdentity.secret(), secret != told else { return }
        telling = true
        Task {
            defer { telling = false }
            // A failure (no connection, say) is left for the next time the app comes forward.
            guard let outcome = try? await backend.join(person: secret) else { return }
            told = secret
            if let note = Self.note(for: outcome) { Breadcrumbs.shared.note(note) }
        }
    }

    /// What to put in the event log about joining, if anything. Pure.
    static func note(for outcome: MoteBackend.Joined) -> String? {
        let brought = "\(outcome.memories) memories, \(outcome.settings) settings, \(outcome.screen) parts of the screen, \(outcome.connections) connections"
        switch outcome.status {
        case "joined":
            return "devices: now one Mote with your other devices (brought \(brought))"
        case "first":
            return "devices: this is the first of your devices to check in"
        default:
            // Already together; worth a line only if something of this device's own came across late.
            let anything = outcome.memories + outcome.settings + outcome.screen + outcome.connections > 0
            return anything ? "devices: brought \(brought) to your other devices" : nil
        }
    }
}
