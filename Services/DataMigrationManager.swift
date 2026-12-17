import Foundation

enum DataLoadingState: Equatable {
    case loading
    case loaded
    case noExistingData
    case migrationRequired(fromVersion: Int)
    case migrationSucceeded(fromVersion: Int)
    case recoveryRequired
    case missingEncryptionKey
    case decryptionError
    case decodingError
    case incompatibleFutureVersion(Int)

    var preventsWrites: Bool {
        switch self {
        case .recoveryRequired, .missingEncryptionKey, .decryptionError, .decodingError, .incompatibleFutureVersion:
            return true
        default:
            return false
        }
    }
}

enum DataMigrationError: Error, Equatable {
    case missingEncryptionKey
    case decryption
    case decoding
    case invalidRelations
    case duplicateIdentifiers
    case futureVersion(Int)
    case storage(SecureStorageError)
}

struct DataLoadResult {
    let data: BodyXStoredData
    let state: DataLoadingState
}

final class DataMigrationManager {
    static let currentSchemaVersion = 2

    private let secureStorage: any SecureStorageProviding
    private let userDefaults: UserDefaults
    private let legacySaveKey: String

    init(
        secureStorage: any SecureStorageProviding,
        userDefaults: UserDefaults = .standard,
        legacySaveKey: String = "bodyx_encounters"
    ) {
        self.secureStorage = secureStorage
        self.userDefaults = userDefaults
        self.legacySaveKey = legacySaveKey
    }

    func load() throws -> DataLoadResult {
        if secureStorage.hasEncryptedData {
            return try loadEncryptedStore()
        }
        return try migrateLegacyUserDefaultsIfNeeded()
    }

    func save(persons: [Person], encounters: [Encounter], previousMetadata: BodyXStorageMetadata?) throws -> BodyXStoredData {
        let now = Date()
        let existingMetadata = previousMetadata ?? .legacy(now: now)
        let data = BodyXStoredData(
            version: Self.currentSchemaVersion,
            persons: persons,
            encounters: encounters,
            metadata: BodyXStorageMetadata(
                databaseID: existingMetadata.databaseID,
                createdAt: existingMetadata.createdAt,
                updatedAt: now,
                migrationHistory: existingMetadata.migrationHistory
            )
        )
        try validate(data)
        try save(data)
        return data
    }

    @discardableResult
    func createManualRecoveryBackup() throws -> URL? {
        try secureStorage.createManualRecoveryBackup()
    }

    func restoreAutomaticBackup() throws -> DataLoadResult {
        try secureStorage.restoreAutomaticBackup()
        return try loadEncryptedStore()
    }

    func deleteAllLocalJournalData() throws {
        try secureStorage.deleteAllLocalJournalData()
        userDefaults.removeObject(forKey: legacySaveKey)
    }

    private func loadEncryptedStore() throws -> DataLoadResult {
        let decrypted: Data
        do {
            guard let data = try secureStorage.loadDecryptedData() else {
                return emptyResult()
            }
            decrypted = data
        } catch let error as SecureStorageError {
            switch error {
            case .missingKeyForExistingData:
                throw DataMigrationError.missingEncryptionKey
            case .decryptionFailed, .invalidEncryptedFile:
                throw DataMigrationError.decryption
            default:
                throw DataMigrationError.storage(error)
            }
        }

        let version = try schemaVersion(in: decrypted)
        guard version <= Self.currentSchemaVersion else {
            throw DataMigrationError.futureVersion(version)
        }

        if version == Self.currentSchemaVersion {
            let decoded = try decodeCurrentData(decrypted)
            try validate(decoded)
            return DataLoadResult(data: decoded, state: .loaded)
        }

        _ = try secureStorage.createManualRecoveryBackup()
        let migrated = try migrate(decrypted, from: version)
        try validate(migrated)
        try save(migrated)
        return DataLoadResult(data: migrated, state: .migrationSucceeded(fromVersion: version))
    }

    private func migrateLegacyUserDefaultsIfNeeded() throws -> DataLoadResult {
        guard let legacyData = userDefaults.data(forKey: legacySaveKey) else {
            return emptyResult()
        }
        let encounters: [Encounter]
        do {
            encounters = try JSONDecoder().decode([Encounter].self, from: legacyData)
        } catch {
            throw DataMigrationError.decoding
        }
        let migrated = makeStoreFromLegacyEncounters(encounters, fromVersion: 0)
        try validate(migrated)
        try save(migrated)
        userDefaults.removeObject(forKey: legacySaveKey)
        return DataLoadResult(data: migrated, state: .migrationSucceeded(fromVersion: 0))
    }

    private func schemaVersion(in data: Data) throws -> Int {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let version = object["version"] as? Int {
            return version
        }
        if (try? JSONDecoder().decode([Encounter].self, from: data)) != nil {
            return 0
        }
        throw DataMigrationError.decoding
    }

    private func migrate(_ data: Data, from version: Int) throws -> BodyXStoredData {
        switch version {
        case 0:
            do {
                let encounters = try JSONDecoder().decode([Encounter].self, from: data)
                return makeStoreFromLegacyEncounters(encounters, fromVersion: version)
            } catch {
                throw DataMigrationError.decoding
            }
        case 1:
            do {
                let legacy = try JSONDecoder().decode(BodyXStoredData.self, from: data)
                return normalizedStore(
                    persons: legacy.persons,
                    encounters: legacy.encounters,
                    metadata: legacy.metadata,
                    fromVersion: version
                )
            } catch let error as DataMigrationError {
                throw error
            } catch {
                throw DataMigrationError.decoding
            }
        default:
            throw DataMigrationError.decoding
        }
    }

    private func decodeCurrentData(_ data: Data) throws -> BodyXStoredData {
        do {
            return try JSONDecoder().decode(BodyXStoredData.self, from: data)
        } catch {
            throw DataMigrationError.decoding
        }
    }

    private func makeStoreFromLegacyEncounters(_ encounters: [Encounter], fromVersion: Int) -> BodyXStoredData {
        normalizedStore(
            persons: [],
            encounters: encounters,
            metadata: .legacy(),
            fromVersion: fromVersion
        )
    }

    private func normalizedStore(
        persons: [Person],
        encounters: [Encounter],
        metadata: BodyXStorageMetadata,
        fromVersion: Int
    ) -> BodyXStoredData {
        var normalizedEncounters = encounters
        var normalizedPersons = persons
        var knownPeople: [UUID: Person] = [:]
        for person in persons where knownPeople[person.id] == nil {
            knownPeople[person.id] = person
        }
        var identifiersByName: [String: UUID] = [:]

        for index in normalizedEncounters.indices {
            let selectedTypes = normalizedEncounters[index].encounterTypes
            normalizedEncounters[index].type = selectedTypes.first
            normalizedEncounters[index].types = selectedTypes

            if normalizedEncounters[index].personId == nil {
                let key = normalizedName(normalizedEncounters[index].firstName)
                normalizedEncounters[index].personId = identifiersByName[key] ?? UUID()
                if !key.isEmpty {
                    identifiersByName[key] = normalizedEncounters[index].personId
                }
            }

            guard let personID = normalizedEncounters[index].personId else { continue }
            if let person = knownPeople[personID] {
                normalizedEncounters[index] = person.applyingIdentity(to: normalizedEncounters[index])
            } else {
                let person = Person(encounter: normalizedEncounters[index], id: personID)
                normalizedPersons.append(person)
                knownPeople[personID] = person
            }
        }

        let usedPersonIDs = Set(normalizedEncounters.compactMap(\.personId))
        normalizedPersons.removeAll { !usedPersonIDs.contains($0.id) }
        let history = Array(Set(metadata.migrationHistory + [fromVersion])).sorted()
        return BodyXStoredData(
            version: Self.currentSchemaVersion,
            persons: normalizedPersons,
            encounters: normalizedEncounters,
            metadata: BodyXStorageMetadata(
                databaseID: metadata.databaseID,
                createdAt: metadata.createdAt,
                updatedAt: Date(),
                migrationHistory: history
            )
        )
    }

    private func validate(_ data: BodyXStoredData) throws {
        guard Set(data.persons.map(\.id)).count == data.persons.count,
              Set(data.encounters.map(\.id)).count == data.encounters.count else {
            throw DataMigrationError.duplicateIdentifiers
        }
        let personIDs = Set(data.persons.map(\.id))
        guard data.encounters.allSatisfy({ encounter in
            guard let personID = encounter.personId else { return false }
            return personIDs.contains(personID)
        }) else {
            throw DataMigrationError.invalidRelations
        }
    }

    private func save(_ data: BodyXStoredData) throws {
        do {
            try secureStorage.saveEncodedData(JSONEncoder().encode(data))
        } catch let error as SecureStorageError {
            throw DataMigrationError.storage(error)
        } catch {
            throw DataMigrationError.decoding
        }
    }

    private func emptyResult() -> DataLoadResult {
        DataLoadResult(
            data: BodyXStoredData(
                version: Self.currentSchemaVersion,
                persons: [],
                encounters: [],
                metadata: .legacy()
            ),
            state: .noExistingData
        )
    }

    private func normalizedName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .diacriticInsensitive, locale: .current)
            .lowercased()
    }
}
