import Foundation
import Security

/// This install's anonymous identity: a random secret kept in the Keychain.
///
/// It is the only credential the app holds. The server stores just its hash
/// and hangs the conversation history off it, so the secret must never be
/// logged or shown. Deleting the app (or the Keychain item) starts a new Mote.
enum InstallIdentity {
    private static let service = "com.gsv.mote.install"
    private static let account = "token"

    static func token() -> String {
        if let existing = read() { return existing }
        let fresh = makeToken()
        store(fresh)
        // If the store failed we still return a token so this launch works;
        // the next launch will simply mint (and try to store) another.
        return read() ?? fresh
    }

    private static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The Keychain group the app shares with its share extension, so that
    /// something shared to Mote arrives as the same person. It is also the
    /// group the app's items were in before there was an extension, so an
    /// existing install keeps its identity.
    static let accessGroup: String? = {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String, !prefix.isEmpty else {
            return nil
        }
        return prefix + "com.gsv.mote"
    }()

    private static var baseQuery: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    private static func read() -> String? {
        if let token = read(matching: baseQuery) { return token }
        // An item saved before the shared group was named would normally be in
        // it anyway; look without the group too rather than risk minting a
        // new identity, which would orphan the person's whole Mote.
        guard accessGroup != nil else { return nil }
        var anywhere = baseQuery
        anywhere[kSecAttrAccessGroup as String] = nil
        return read(matching: anywhere)
    }

    private static func read(matching base: [String: Any]) -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8),
              token.count >= 32
        else { return nil }
        return token
    }

    private static func store(_ token: String) {
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(token.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemDelete(baseQuery as CFDictionary)
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
