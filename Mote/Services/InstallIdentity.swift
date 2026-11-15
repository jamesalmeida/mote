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

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func read() -> String? {
        var query = baseQuery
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
