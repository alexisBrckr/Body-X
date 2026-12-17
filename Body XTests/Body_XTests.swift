import Foundation
import Testing
@testable import Body_X

@MainActor
@Suite("Local data migrations", .serialized)
struct DataMigrationManagerTests {
    @Test("Update with no encounters")
    func emptyStore() throws {
        let storage = MemorySecureStorage()
        let manager = makeManager(storage: storage)

        let result = try manager.load()

        #expect(result.state == .noExistingData)
        #expect(result.data.encounters.isEmpty)
        #expect(result.data.persons.isEmpty)
    }

    @Test("One hundred encounters preserve identifiers and relationships")
    func oneHundredEncounters() throws {
        let personID = UUID()
        let person = Person(
            id: personID,
            firstName: "Alex",
            photoDataBase64: Data("avatar".utf8).base64EncodedString()
        )
        let encounters = (0..<100).map { index in
            makeEncounter(
                id: UUID(),
                personID: personID,
                name: "Alex",
                types: index.isMultiple(of: 2) ? [.body, .kiss] : [.preli],
                photo: Data("photo-\(index)".utf8).base64EncodedString()
            )
        }
        let originalIDs = Set(encounters.map(\.id))
        let storage = MemorySecureStorage(
            encryptedData: try JSONEncoder().encode(
                BodyXStoredData(version: 1, persons: [person], encounters: encounters)
            )
        )
        let manager = makeManager(storage: storage)

        let result = try manager.load()

        #expect(result.state == .migrationSucceeded(fromVersion: 1))
        #expect(result.data.encounters.count == 100)
        #expect(Set(result.data.encounters.map(\.id)) == originalIDs)
        #expect(result.data.encounters.allSatisfy { $0.personId == personID })
        #expect(result.data.persons.first?.photoDataBase64 == person.photoDataBase64)
        #expect(result.data.encounters.contains { $0.encounterTypes == [.body, .kiss] })
        #expect(storage.backupCount == 1)
    }

    @Test("Legacy encounter array migrates and remains readable after restart")
    func legacyArrayAndRestart() throws {
        let encounterID = UUID()
        let legacy = [
            makeEncounter(
                id: encounterID,
                personID: nil,
                name: "Sam",
                types: [.body, .preli, .kiss],
                photo: Data("private-photo".utf8).base64EncodedString()
            )
        ]
        let storage = MemorySecureStorage(encryptedData: try JSONEncoder().encode(legacy))
        let firstManager = makeManager(storage: storage)

        let migrated = try firstManager.load()
        let restarted = try makeManager(storage: storage).load()

        #expect(migrated.state == .migrationSucceeded(fromVersion: 0))
        #expect(restarted.state == .loaded)
        #expect(restarted.data.encounters.first?.id == encounterID)
        #expect(restarted.data.encounters.first?.photoDataBase64 == legacy[0].photoDataBase64)
        #expect(restarted.data.encounters.first?.encounterTypes == [.body, .preli, .kiss])
        #expect(restarted.data.encounters.first?.personId == restarted.data.persons.first?.id)
    }

    @Test("Several encounters keep the same person")
    func repeatedPerson() throws {
        let personID = UUID()
        let person = Person(id: personID, firstName: "Charlie")
        let encounters = [
            makeEncounter(personID: personID, name: "Charlie", types: [.body]),
            makeEncounter(personID: personID, name: "Charlie", types: [.kiss])
        ]
        let storage = MemorySecureStorage(
            encryptedData: try JSONEncoder().encode(
                BodyXStoredData(version: 1, persons: [person], encounters: encounters)
            )
        )

        let result = try makeManager(storage: storage).load()

        #expect(result.data.persons.count == 1)
        #expect(result.data.encounters.allSatisfy { $0.personId == personID })
    }

    @Test("Interrupted migration never overwrites the source")
    func interruptedMigration() throws {
        let source = try JSONEncoder().encode([
            makeEncounter(personID: nil, name: "Source", types: [.body])
        ])
        let storage = MemorySecureStorage(encryptedData: source)
        storage.saveError = .io

        do {
            _ = try makeManager(storage: storage).load()
            Issue.record("The migration should fail")
        } catch {
            #expect(storage.encryptedData == source)
            #expect(storage.backupCount == 1)
        }
    }

    @Test("Corrupt file reports a decoding error")
    func corruptFile() {
        let storage = MemorySecureStorage(encryptedData: Data("{not-json".utf8))

        do {
            _ = try makeManager(storage: storage).load()
            Issue.record("A corrupt file must not load")
        } catch {
            #expect(error as? DataMigrationError == .decoding)
            #expect(storage.saveCount == 0)
        }
    }

    @Test("Missing encryption key is reported without writing")
    func missingKey() {
        let storage = MemorySecureStorage(encryptedData: Data([0x01]))
        storage.loadError = .missingKeyForExistingData

        do {
            _ = try makeManager(storage: storage).load()
            Issue.record("A missing key must stop loading")
        } catch {
            #expect(error as? DataMigrationError == .missingEncryptionKey)
            #expect(storage.saveCount == 0)
            #expect(storage.encryptedData == Data([0x01]))
        }
    }

    @Test("Journal loading exposes a dedicated missing-key state")
    func missingKeyLoadingState() {
        let source = Data([0x04, 0x05])
        let storage = MemorySecureStorage(encryptedData: source)
        storage.loadError = .missingKeyForExistingData
        let journal = EncounterViewModel(migrationManager: makeManager(storage: storage))

        #expect(journal.loadingState == .missingEncryptionKey)
        #expect(storage.saveCount == 0)
        #expect(storage.encryptedData == source)
    }

    @Test("A damaged encrypted file remains distinct from a missing key")
    func damagedEncryptedFile() {
        let source = Data([0x02, 0x03])
        let storage = MemorySecureStorage(encryptedData: source)
        storage.loadError = .decryptionFailed

        do {
            _ = try makeManager(storage: storage).load()
            Issue.record("A damaged encrypted file must stop loading")
        } catch {
            #expect(error as? DataMigrationError == .decryption)
            #expect(storage.saveCount == 0)
            #expect(storage.encryptedData == source)
        }
    }

    @Test("Future schemas are rejected without overwrite")
    func futureVersion() throws {
        let storage = MemorySecureStorage(
            encryptedData: try JSONEncoder().encode(
                BodyXStoredData(
                    version: DataMigrationManager.currentSchemaVersion + 1,
                    persons: [],
                    encounters: []
                )
            )
        )

        do {
            _ = try makeManager(storage: storage).load()
            Issue.record("A future schema must not load")
        } catch {
            #expect(
                error as? DataMigrationError ==
                    .futureVersion(DataMigrationManager.currentSchemaVersion + 1)
            )
            #expect(storage.saveCount == 0)
        }
    }

    private func makeManager(storage: MemorySecureStorage) -> DataMigrationManager {
        let suiteName = "BodyXTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return DataMigrationManager(
            secureStorage: storage,
            userDefaults: defaults,
            legacySaveKey: "legacy"
        )
    }

    private func makeEncounter(
        id: UUID = UUID(),
        personID: UUID?,
        name: String,
        types: [EncounterType],
        photo: String = ""
    ) -> Encounter {
        Encounter(
            id: id,
            personId: personID,
            firstName: name,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            context: .friends,
            city: "Paris",
            rating: 4.5,
            note: "Private",
            pinOnMap: true,
            type: types.first,
            types: types,
            tags: ["tag"],
            latitude: 48.8566,
            longitude: 2.3522,
            photoDataBase64: photo
        )
    }
}

private final class MemorySecureStorage: SecureStorageProviding {
    var encryptedData: Data?
    var loadError: SecureStorageError?
    var saveError: SecureStorageError?
    private(set) var saveCount = 0
    private(set) var backupCount = 0

    init(encryptedData: Data? = nil) {
        self.encryptedData = encryptedData
    }

    var hasEncryptedData: Bool {
        encryptedData != nil
    }

    func saveEncodedData(_ data: Data) throws {
        saveCount += 1
        if let saveError {
            throw saveError
        }
        encryptedData = data
    }

    func loadDecryptedData() throws -> Data? {
        if let loadError {
            throw loadError
        }
        return encryptedData
    }

    func createManualRecoveryBackup() throws -> URL? {
        backupCount += 1
        return URL(fileURLWithPath: "/tmp/bodyx-test-recovery.secure")
    }

    func restoreAutomaticBackup() throws {}

    func deleteAllLocalJournalData() throws {
        encryptedData = nil
    }
}
