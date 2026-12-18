import Foundation
import Security

/// Mémorise à quel compte le journal de cet appareil est rattaché (au plus un).
/// Stocké hors du journal chiffré pour ne pas modifier son format.
nonisolated protocol AccountLinkStore: AnyObject {
    func linkedUID() -> String?
    func link(uid: String) throws
    func unlink() throws
}

nonisolated final class MemoryAccountLinkStore: AccountLinkStore {
    private var uid: String?
    init(uid: String? = nil) { self.uid = uid }
    func linkedUID() -> String? { uid }
    func link(uid: String) throws { self.uid = uid }
    func unlink() throws { uid = nil }
}

nonisolated final class KeychainAccountLinkStore: AccountLinkStore {
    struct KeychainError: Error { let status: OSStatus }

    private let service = "com.bodyx.account"
    private let account = "link.uid"

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func linkedUID() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func link(uid: String) throws {
        try unlink()
        var query = baseQuery
        query[kSecValueData as String] = Data(uid.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func unlink() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }
}
