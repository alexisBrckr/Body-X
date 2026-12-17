import Foundation
import CryptoKit
import Security

/// Enregistrement tel que stocké sur le serveur : contenu opaque + métadonnées minimales.
nonisolated struct RemoteRecord: Equatable, Sendable {
    let recordID: UUID
    let kind: String          // "encounter" ou "person"
    let payload: Data         // nonce ‖ chiffré ‖ tag
    let modifiedAt: Date
    let deleted: Bool
    var seq: Int64 = 0
}

nonisolated struct RemoteKeyBundle: Equatable, Sendable {
    let wrappedKey: Data
    let salt: Data
}

nonisolated enum SyncError: Error, Equatable {
    case network
    case unauthorized
    case server
    case keyBundleAlreadyExists
    case missingKey
    case conflict
    /// Trop de suppressions d'un coup : on s'arrête avant d'effacer quoi que ce soit.
    case massDeletion(count: Int, fromServer: Bool)
}

/// Dernier état synchronisé : sert à détecter ce qui a changé localement.
/// Ne contient que des empreintes (jamais de contenu du journal).
nonisolated struct SyncState: Codable, Equatable, Sendable {
    nonisolated struct Entry: Codable, Equatable, Sendable {
        var hash: String
        var modifiedAt: Date
        var kind: String
        var deleted: Bool = false
    }
    var cursor: Int64 = 0
    var records: [String: Entry] = [:]
}

/// Photo instantanée du journal local, prise sans verrouiller l'interface.
nonisolated struct JournalSnapshot: Sendable {
    var persons: [Person]
    var encounters: [Encounter]
}

/// Modifications reçues du serveur, à appliquer au journal local.
nonisolated struct JournalChanges: Sendable, Equatable {
    var persons: [Person] = []
    var encounters: [Encounter] = []
    var deletedPersonIDs: Set<UUID> = []
    var deletedEncounterIDs: Set<UUID> = []
    var isEmpty: Bool {
        persons.isEmpty && encounters.isEmpty && deletedPersonIDs.isEmpty && deletedEncounterIDs.isEmpty
    }
}

extension Person: @unchecked Sendable {}
extension Encounter: @unchecked Sendable {}
extension Person: Equatable {
    static func == (l: Person, r: Person) -> Bool { l.id == r.id && SyncCodec.hash(l) == SyncCodec.hash(r) }
}
extension Encounter: Equatable {
    static func == (l: Encounter, r: Encounter) -> Bool { l.id == r.id && SyncCodec.hash(l) == SyncCodec.hash(r) }
}

nonisolated enum SyncCodec {
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    private static let decoder = JSONDecoder()

    static func encode<T: Encodable>(_ value: T) throws -> Data { try encoder.encode(value) }
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T { try decoder.decode(type, from: data) }

    static func hash<T: Encodable>(_ value: T) -> String {
        guard let data = try? encoder.encode(value) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Stockage local de l'état et de la clé

nonisolated protocol JournalKeyStore: AnyObject {
    func key(for uid: String) -> SymmetricKey?
    func save(_ key: SymmetricKey, for uid: String) throws
    func remove(for uid: String)
}

nonisolated final class MemoryJournalKeyStore: JournalKeyStore {
    private var keys: [String: SymmetricKey] = [:]
    func key(for uid: String) -> SymmetricKey? { keys[uid] }
    func save(_ key: SymmetricKey, for uid: String) throws { keys[uid] = key }
    func remove(for uid: String) { keys[uid] = nil }
}

/// Clé du journal dans le Trousseau iCloud : elle suit l'identifiant Apple de l'utilisateur sur ses
/// appareils, chiffrée de bout en bout par Apple (ni Body X ni Supabase ne peuvent la lire).
nonisolated final class KeychainJournalKeyStore: JournalKeyStore {
    struct KeychainError: Error { let status: OSStatus }
    private let service = "com.bodyx.sync"

    private func query(_ uid: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "journal.key." + uid,
         kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
    }

    func key(for uid: String) -> SymmetricKey? {
        var q = query(uid)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    func save(_ key: SymmetricKey, for uid: String) throws {
        remove(for: uid)
        var q = query(uid)
        q[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        q[kSecAttrSynchronizable as String] = kCFBooleanTrue
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func remove(for uid: String) { SecItemDelete(query(uid) as CFDictionary) }
}

nonisolated protocol SyncStateStore: AnyObject {
    func load(uid: String) -> SyncState
    func save(_ state: SyncState, uid: String) throws
    func remove(uid: String)
}

nonisolated final class MemorySyncStateStore: SyncStateStore {
    private var states: [String: SyncState] = [:]
    func load(uid: String) -> SyncState { states[uid] ?? SyncState() }
    func save(_ state: SyncState, uid: String) throws { states[uid] = state }
    func remove(uid: String) { states[uid] = nil }
}

nonisolated final class FileSyncStateStore: SyncStateStore {
    private func url(_ uid: String) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("BodyXSync", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state-\(uid).json")
    }

    func load(uid: String) -> SyncState {
        guard let url = try? url(uid), let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(SyncState.self, from: data) else { return SyncState() }
        return state
    }

    func save(_ state: SyncState, uid: String) throws {
        try JSONEncoder().encode(state).write(to: url(uid), options: [.atomic, .completeFileProtection])
    }

    func remove(uid: String) { if let url = try? url(uid) { try? FileManager.default.removeItem(at: url) } }
}
