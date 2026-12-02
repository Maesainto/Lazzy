import Foundation
import Security

extension Notification.Name {
    /// Publiée à la connexion, à la déconnexion et à l'expiration du jeton.
    static let lazzySessionChanged = Notification.Name("lazzySessionChanged")
}

/// Garde le jeton de connexion (JWT) dans le trousseau iOS, jamais dans UserDefaults.
@MainActor
final class SessionStore {
    static let shared = SessionStore()

    private let service = "fr.lazzy.api"
    private let account = "accessToken"
    private(set) var token: String?

    var isLoggedIn: Bool { token != nil }

    private init() {
        token = readToken()
    }

    func save(token: String) {
        deleteToken()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(token.utf8)
        ]
        SecItemAdd(item as CFDictionary, nil)
        self.token = token
        NotificationCenter.default.post(name: .lazzySessionChanged, object: nil)
    }

    func logOut() {
        deleteToken()
        token = nil
        NotificationCenter.default.post(name: .lazzySessionChanged, object: nil)
    }

    private func readToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
