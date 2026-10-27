import Foundation
import CryptoKit
import Security
import CommonCrypto

enum SyncKeyError: Error, Equatable {
    case randomGenerationFailed
    case invalidRecoveryCode
    case derivationFailed
    case invalidEnvelope
    case decryptionFailed
    case keychain(OSStatus)
    case stateOwnerMismatch
    case io
}

struct CreatedSyncKey {
    let key: SymmetricKey
    let envelope: SyncKeyEnvelope
    let recoveryCode: String
}

final class SyncKeyManager {
    static let pbkdf2Iterations = 600_000

    private let keychainService = "com.bodyx.sync"
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    func createKey() throws -> CreatedSyncKey {
        let syncKeyData = try randomData(count: 32)
        let recoverySecret = try randomData(count: 20)
        let recoveryCode = Self.base32Encode(recoverySecret)
            .split(every: 4)
            .joined(separator: "-")
        let salt = try randomData(count: 16)
        let wrappingKey = try deriveWrappingKey(
            recoveryCode: recoveryCode,
            salt: salt,
            iterations: Self.pbkdf2Iterations
        )
        let wrappedKey = try seal(
            syncKeyData,
            using: wrappingKey,
            context: "bodyx-sync-key-envelope-v1"
        )
        return CreatedSyncKey(
            key: SymmetricKey(data: syncKeyData),
            envelope: SyncKeyEnvelope(
                version: SyncKeyEnvelope.currentVersion,
                kdf: "PBKDF2-HMAC-SHA256",
                iterations: Self.pbkdf2Iterations,
                salt: salt,
                wrappedKey: wrappedKey,
                createdAt: Date()
            ),
            recoveryCode: recoveryCode
        )
    }

    func recoverKey(using recoveryCode: String, envelope: SyncKeyEnvelope) throws -> SymmetricKey {
        guard envelope.version == SyncKeyEnvelope.currentVersion,
              envelope.kdf == "PBKDF2-HMAC-SHA256",
              (100_000...2_000_000).contains(envelope.iterations),
              envelope.salt.count >= 16 else {
            throw SyncKeyError.invalidEnvelope
        }
        let wrappingKey = try deriveWrappingKey(
            recoveryCode: recoveryCode,
            salt: envelope.salt,
            iterations: envelope.iterations
        )
        do {
            let keyData = try open(
                envelope.wrappedKey,
                using: wrappingKey,
                context: "bodyx-sync-key-envelope-v1"
            )
            guard keyData.count == 32 else { throw SyncKeyError.invalidEnvelope }
            return SymmetricKey(data: keyData)
        } catch {
            throw SyncKeyError.invalidRecoveryCode
        }
    }

    func storeKey(_ key: SymmetricKey, for uid: String) throws {
        let data = key.withUnsafeBytes { Data($0) }
        let query = keychainQuery(for: uid, synchronizable: true)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = query
            attributes.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw SyncKeyError.keychain(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw SyncKeyError.keychain(updateStatus)
        }

        // Remove the former device-only copy only after the iCloud copy exists.
        let legacyStatus = SecItemDelete(
            keychainQuery(for: uid, synchronizable: false) as CFDictionary
        )
        guard legacyStatus == errSecSuccess || legacyStatus == errSecItemNotFound else {
            throw SyncKeyError.keychain(legacyStatus)
        }
    }

    func loadKey(for uid: String) throws -> SymmetricKey? {
        // A device-only key may already protect this device's journal and sync
        // metadata. During the one-time iCloud migration it must win over a
        // concurrently-created cloud key from an otherwise empty device.
        switch readKeyData(for: uid, synchronizable: false) {
        case .success(let data?):
            let key = SymmetricKey(data: data)
            // Migration is best effort: the local key remains usable if
            // iCloud Keychain is temporarily unavailable.
            try? storeKey(key, for: uid)
            return key
        case .success(nil):
            break
        case .failure(let error):
            throw error
        }

        switch readKeyData(for: uid, synchronizable: true) {
        case .success(let data?):
            return SymmetricKey(data: data)
        case .success(nil):
            return nil
        case .failure(let error):
            throw error
        }
    }

    func removeKey(for uid: String) throws {
        for synchronizable in [true, false] {
            let status = SecItemDelete(
                keychainQuery(for: uid, synchronizable: synchronizable) as CFDictionary
            )
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw SyncKeyError.keychain(status)
            }
        }
    }

    private func readKeyData(
        for uid: String,
        synchronizable: Bool
    ) -> Result<Data?, SyncKeyError> {
        var query = keychainQuery(for: uid, synchronizable: synchronizable)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .success(nil) }
        guard status == errSecSuccess else { return .failure(.keychain(status)) }
        guard let data = result as? Data, data.count == 32 else {
            return .failure(.invalidEnvelope)
        }
        return .success(data)
    }

    private func keychainQuery(for uid: String, synchronizable: Bool) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "sync.key.\(uid)",
            kSecAttrSynchronizable as String: synchronizable
        ]
    }

    private func deriveWrappingKey(
        recoveryCode: String,
        salt: Data,
        iterations: Int
    ) throws -> SymmetricKey {
        let password = recoveryCode
            .uppercased()
            .filter { $0.isLetter || $0.isNumber }
        guard password.count >= 24 else { throw SyncKeyError.invalidRecoveryCode }

        let outputByteCount = 32
        var derived = Data(count: outputByteCount)
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                password.withCString { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes,
                        password.utf8.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        outputByteCount
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw SyncKeyError.derivationFailed }
        return SymmetricKey(data: derived)
    }

    private func randomData(count: Int) throws -> Data {
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, count, bytes.baseAddress!)
        }
        guard status == errSecSuccess else { throw SyncKeyError.randomGenerationFailed }
        return data
    }

    private func seal(_ data: Data, using key: SymmetricKey, context: String) throws -> Data {
        let box = try AES.GCM.seal(data, using: key, authenticating: Data(context.utf8))
        guard let combined = box.combined else { throw SyncKeyError.decryptionFailed }
        return combined
    }

    private func open(_ data: Data, using key: SymmetricKey, context: String) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(box, using: key, authenticating: Data(context.utf8))
        } catch {
            throw SyncKeyError.decryptionFailed
        }
    }

    private static func base32Encode(_ data: Data) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var buffer = 0
        var bits = 0
        var output = ""
        for byte in data {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                output.append(alphabet[(buffer >> bits) & 31])
            }
        }
        if bits > 0 {
            output.append(alphabet[(buffer << (5 - bits)) & 31])
        }
        return output
    }
}

final class SyncLocalStateStore {
    private let fileManager: FileManager
    private let directory: URL

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.directory = directory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("BodyXSync", isDirectory: true)
    }

    func load(uid: String, key: SymmetricKey) throws -> SyncLocalState {
        let url = stateURL(uid: uid)
        guard fileManager.fileExists(atPath: url.path) else {
            return SyncLocalState(ownerUID: uid)
        }
        do {
            let encrypted = try Data(contentsOf: url)
            let box = try AES.GCM.SealedBox(combined: encrypted)
            let data = try AES.GCM.open(
                box,
                using: key,
                authenticating: Data("bodyx-sync-local-state-v1".utf8)
            )
            let state = try JSONDecoder().decode(SyncLocalState.self, from: data)
            guard state.ownerUID == uid else { throw SyncKeyError.stateOwnerMismatch }
            return state
        } catch let error as SyncKeyError {
            throw error
        } catch {
            throw SyncKeyError.decryptionFailed
        }
    }

    func save(_ state: SyncLocalState, key: SymmetricKey) throws {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        do {
            let data = try JSONEncoder().encode(state)
            let box = try AES.GCM.seal(
                data,
                using: key,
                authenticating: Data("bodyx-sync-local-state-v1".utf8)
            )
            guard let encrypted = box.combined else { throw SyncKeyError.io }
            try encrypted.write(
                to: stateURL(uid: state.ownerUID),
                options: [.atomic, .completeFileProtection]
            )
        } catch let error as SyncKeyError {
            throw error
        } catch {
            throw SyncKeyError.io
        }
    }

    func remove(uid: String) throws {
        let url = stateURL(uid: uid)
        guard fileManager.fileExists(atPath: url.path) else { return }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw SyncKeyError.io
        }
    }

    private func stateURL(uid: String) -> URL {
        let digest = SHA256.hash(data: Data(uid.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(name).secure")
    }
}

private extension String {
    func split(every length: Int) -> [String] {
        guard length > 0 else { return [self] }
        var result: [String] = []
        var index = startIndex
        while index < endIndex {
            let next = self.index(index, offsetBy: length, limitedBy: endIndex) ?? endIndex
            result.append(String(self[index..<next]))
            index = next
        }
        return result
    }
}
