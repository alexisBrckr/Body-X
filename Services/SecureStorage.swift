import Foundation
import Security
import CryptoKit

enum SecureStorageError: Error, Equatable {
    case keychain(OSStatus)
    case missingKeyForExistingData
    case encryptionFailed
    case decryptionFailed
    case invalidEncryptedFile
    case io
}

protocol SecureStorageProviding {
    var hasEncryptedData: Bool { get }
    func saveEncodedData(_ data: Data) throws
    func loadDecryptedData() throws -> Data?
    func createManualRecoveryBackup() throws -> URL?
    func restoreAutomaticBackup() throws
    func deleteAllLocalJournalData() throws
}

final class SecureStorage: SecureStorageProviding {
    private let service: String
    private let account: String
    private let fileManager: FileManager
    private let storageDirectory: URL
    private let fileName: String
    private let lock = NSLock()

    init(
        service: String = "com.bodyx.secure",
        account: String = "encounters.key",
        fileManager: FileManager = .default,
        storageDirectory: URL? = nil,
        fileName: String = "encounters.secure"
    ) {
        self.service = service
        self.account = account
        self.fileManager = fileManager
        self.storageDirectory = storageDirectory ?? fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        self.fileName = fileName
    }

    var hasEncryptedData: Bool {
        withLock { fileManager.fileExists(atPath: fileURL.path) }
    }

    var encryptedFileURL: URL {
        fileURL
    }

    func save<T: Encodable>(_ value: T) throws {
        let data = try JSONEncoder().encode(value)
        try saveEncodedData(data)
    }

    func saveEncodedData(_ data: Data) throws {
        try withLock {
            try ensureStorageDirectory()
            let key = try encryptionKeyForWrite()
            let sealed = try AES.GCM.seal(data, using: key)
            guard let combined = sealed.combined else {
                throw SecureStorageError.encryptionFailed
            }

            let candidateURL = storageDirectory.appendingPathComponent("\(fileName).candidate")
            defer { try? fileManager.removeItem(at: candidateURL) }

            do {
                try combined.write(to: candidateURL, options: [.atomic, .completeFileProtection])
                _ = try decryptFile(at: candidateURL, using: key)
                try createAutomaticBackupIfNeeded()
                try combined.write(to: fileURL, options: [.atomic, .completeFileProtection])
            } catch let error as SecureStorageError {
                throw error
            } catch {
                throw SecureStorageError.io
            }
        }
    }

    func loadDecryptedData() throws -> Data? {
        try withLock {
            guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
            guard let keyData = try readKeyData() else {
                throw SecureStorageError.missingKeyForExistingData
            }
            return try decryptFile(at: fileURL, using: SymmetricKey(data: keyData))
        }
    }

    func load<T: Decodable>(_ type: T.Type) throws -> T? {
        guard let data = try loadDecryptedData() else { return nil }
        return try JSONDecoder().decode(type, from: data)
    }

    @discardableResult
    func createManualRecoveryBackup() throws -> URL? {
        try withLock {
            try createRecoveryBackupUnlocked()
        }
    }

    func restoreAutomaticBackup() throws {
        try withLock {
            guard fileManager.fileExists(atPath: automaticBackupURL.path) else {
                throw SecureStorageError.io
            }
            guard let keyData = try readKeyData() else {
                throw SecureStorageError.missingKeyForExistingData
            }
            _ = try decryptFile(at: automaticBackupURL, using: SymmetricKey(data: keyData))
            _ = try createRecoveryBackupUnlocked()
            do {
                try fileManager.copyItemReplacingItem(at: automaticBackupURL, to: fileURL)
            } catch {
                throw SecureStorageError.io
            }
        }
    }

    func deleteAllLocalJournalData() throws {
        try withLock {
            do {
                let recoveryFiles = (try? fileManager.contentsOfDirectory(
                    at: storageDirectory,
                    includingPropertiesForKeys: nil
                ))?.filter { $0.lastPathComponent.hasPrefix("BodyX-Recovery-") } ?? []
                let files = [
                    fileURL,
                    automaticBackupURL,
                    storageDirectory.appendingPathComponent("\(fileName).candidate")
                ] + recoveryFiles

                for url in files where fileManager.fileExists(atPath: url.path) {
                    try fileManager.removeItem(at: url)
                }

                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account
                ]
                let status = SecItemDelete(query as CFDictionary)
                guard status == errSecSuccess || status == errSecItemNotFound else {
                    throw SecureStorageError.keychain(status)
                }
            } catch let error as SecureStorageError {
                throw error
            } catch {
                throw SecureStorageError.io
            }
        }
    }

    private var fileURL: URL {
        storageDirectory.appendingPathComponent(fileName)
    }

    private var automaticBackupURL: URL {
        storageDirectory.appendingPathComponent("\(fileName).previous")
    }

    private func ensureStorageDirectory() throws {
        guard !fileManager.fileExists(atPath: storageDirectory.path) else { return }
        do {
            try fileManager.createDirectory(
                at: storageDirectory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
        } catch {
            throw SecureStorageError.io
        }
    }

    private func createAutomaticBackupIfNeeded() throws {
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        do {
            try fileManager.copyItemReplacingItem(at: fileURL, to: automaticBackupURL)
        } catch {
            throw SecureStorageError.io
        }
    }

    private func createRecoveryBackupUnlocked() throws -> URL? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        try ensureStorageDirectory()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let url = storageDirectory.appendingPathComponent(
            "BodyX-Recovery-\(formatter.string(from: Date())).secure"
        )
        do {
            try fileManager.copyItem(at: fileURL, to: url)
            return url
        } catch {
            throw SecureStorageError.io
        }
    }

    private func decryptFile(at url: URL, using key: SymmetricKey) throws -> Data {
        do {
            let encrypted = try Data(contentsOf: url)
            let box = try AES.GCM.SealedBox(combined: encrypted)
            return try AES.GCM.open(box, using: key)
        } catch is CocoaError {
            throw SecureStorageError.io
        } catch {
            throw SecureStorageError.decryptionFailed
        }
    }

    private func encryptionKeyForWrite() throws -> SymmetricKey {
        if let data = try readKeyData() {
            return SymmetricKey(data: data)
        }
        guard !fileManager.fileExists(atPath: fileURL.path) else {
            throw SecureStorageError.missingKeyForExistingData
        }
        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        try storeKeyData(data)
        return key
    }

    private func readKeyData() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SecureStorageError.keychain(status) }
        guard let data = item as? Data else { throw SecureStorageError.invalidEncryptedFile }
        return data
    }

    private func storeKeyData(_ data: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw SecureStorageError.keychain(status) }
    }

    private func withLock<T>(_ operation: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation()
    }
}

private extension FileManager {
    func copyItemReplacingItem(at sourceURL: URL, to destinationURL: URL) throws {
        let temporaryURL = destinationURL
            .deletingLastPathComponent()
            .appendingPathComponent("\(destinationURL.lastPathComponent).copying")
        if fileExists(atPath: temporaryURL.path) {
            try removeItem(at: temporaryURL)
        }
        try copyItem(at: sourceURL, to: temporaryURL)
        if fileExists(atPath: destinationURL.path) {
            _ = try replaceItemAt(destinationURL, withItemAt: temporaryURL)
        } else {
            try moveItem(at: temporaryURL, to: destinationURL)
        }
    }
}

enum AppPasscodeStoreError: Error {
    case invalidPasscode
    case keychain(OSStatus)
    case decoding
}

enum AppPasscodeStore {
    static let minimumLength = 4
    static let maximumLength = 6

    private static let service = "com.bodyx.secure"
    private static let account = "app.passcode"

    static var hasPasscode: Bool {
        (try? readRecord()) != nil
    }

    static func normalized(_ value: String) -> String {
        String(value.filter(\.isNumber).prefix(maximumLength))
    }

    static func set(_ passcode: String) throws {
        let passcode = normalized(passcode)
        guard passcode.count >= minimumLength else { throw AppPasscodeStoreError.invalidPasscode }

        let salt = UUID().uuidString
        let record = AppPasscodeRecord(
            salt: salt,
            hash: hash(passcode: passcode, salt: salt)
        )
        let data = try JSONEncoder().encode(record)

        var query = baseQuery
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw AppPasscodeStoreError.keychain(status) }
    }

    static func validate(_ passcode: String) -> Bool {
        guard let record = try? readRecord() else { return false }
        return hash(passcode: normalized(passcode), salt: record.salt) == record.hash
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func readRecord() throws -> AppPasscodeRecord? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw AppPasscodeStoreError.keychain(status) }
        guard let data = item as? Data else { throw AppPasscodeStoreError.decoding }

        return try JSONDecoder().decode(AppPasscodeRecord.self, from: data)
    }

    private static func hash(passcode: String, salt: String) -> String {
        let data = Data("\(salt):\(passcode)".utf8)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

private struct AppPasscodeRecord: Codable {
    let salt: String
    let hash: String
}
