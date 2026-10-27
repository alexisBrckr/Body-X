import CryptoKit
import Foundation
import Security
import Testing
@testable import Body_X

@Suite("Synchronization recovery keys", .serialized)
struct SyncKeyManagerTests {
    @Test("Recovery phrase unwraps the same 256-bit synchronization key")
    func recoveryRoundTrip() throws {
        let manager = SyncKeyManager()
        let created = try manager.createKey()
        let recovered = try manager.recoverKey(
            using: created.recoveryCode,
            envelope: created.envelope
        )

        #expect(keyData(created.key) == keyData(recovered))
        #expect(created.envelope.kdf == "PBKDF2-HMAC-SHA256")
        #expect(created.envelope.iterations == SyncKeyManager.pbkdf2Iterations)
        #expect(created.envelope.wrappedKey.range(of: Data(created.recoveryCode.utf8)) == nil)
    }

    @Test("Incorrect recovery phrase never returns a key")
    func wrongRecoveryPhrase() throws {
        let manager = SyncKeyManager()
        let created = try manager.createKey()

        #expect(throws: SyncKeyError.invalidRecoveryCode) {
            _ = try manager.recoverKey(
                using: "AAAA-BBBB-CCCC-DDDD-EEEE-FFFF-GGGG-HHHH",
                envelope: created.envelope
            )
        }
    }

    @Test("Synchronization key is available to another manager through the keychain")
    func synchronizedKeychainRoundTrip() throws {
        let uid = "sync-keychain-\(UUID().uuidString)"
        let writer = SyncKeyManager()
        let reader = SyncKeyManager()
        let created = try writer.createKey()

        defer { try? writer.removeKey(for: uid) }

        try writer.storeKey(created.key, for: uid)
        let storedKey = try reader.loadKey(for: uid)
        let loaded = try #require(storedKey)

        #expect(keyData(created.key) == keyData(loaded))
    }

    @Test("A legacy device key wins during the iCloud migration")
    func legacyKeyWinsMigrationRace() throws {
        let uid = "sync-keychain-race-\(UUID().uuidString)"
        let manager = SyncKeyManager()
        let cloudKey = try manager.createKey().key
        let legacyKey = try manager.createKey().key

        defer { try? manager.removeKey(for: uid) }
        try manager.storeKey(cloudKey, for: uid)
        try storeLegacyKey(legacyKey, uid: uid)

        let loadedKey = try manager.loadKey(for: uid)
        let loaded = try #require(loadedKey)
        #expect(keyData(loaded) == keyData(legacyKey))
        let migratedKey = try manager.loadKey(for: uid)
        let migrated = try #require(migratedKey)
        #expect(keyData(migrated) == keyData(legacyKey))
    }

    private func keyData(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    private func storeLegacyKey(_ key: SymmetricKey, uid: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.bodyx.sync",
            kSecAttrAccount as String: "sync.key.\(uid)",
            kSecAttrSynchronizable as String: false,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: keyData(key)
        ]
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        #expect(status == errSecSuccess)
    }
}
