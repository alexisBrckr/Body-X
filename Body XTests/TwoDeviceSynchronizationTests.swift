import CryptoKit
import Foundation
import Testing
@testable import Body_X

@MainActor
@Suite("Two-device encrypted synchronization", .serialized)
struct TwoDeviceSynchronizationTests {
    @Test("Network recovery and account changes preserve isolation")
    func networkRecoveryAndAccountIsolation() async throws {
        let uid = "sync-network-\(UUID().uuidString)"
        let otherUID = "sync-other-\(UUID().uuidString)"
        let keyManager = SyncKeyManager()
        let remote = IntegrationSyncService()
        let defaults = makeDefaults()
        let stateDirectory = temporaryDirectory()
        let journal = makeJournal(storage: IntegrationMemorySecureStorage())
        let synchronization = SynchronizationViewModel(
            encounterViewModel: journal,
            service: remote,
            keyManager: keyManager,
            stateStore: SyncLocalStateStore(directory: stateDirectory),
            attachmentService: IntegrationAttachmentService(),
            defaults: defaults
        )

        defer {
            try? keyManager.removeKey(for: uid)
            try? keyManager.removeKey(for: otherUID)
            defaults.removePersistentDomain(forName: firstDefaultsSuite(defaults))
            try? FileManager.default.removeItem(at: stateDirectory)
        }

        await synchronization.accountChanged(to: uid)
        await synchronization.prepareSynchronization()
        #expect(synchronization.recoveryCodeToDisplay != nil)
        await synchronization.confirmRecoveryCodeSaved()

        remote.fetchError = .network
        await synchronization.synchronizeNow()
        #expect(synchronization.status == .offline)

        remote.fetchError = nil
        await synchronization.synchronizeNow()
        if case .synchronized = synchronization.status {
            // Expected recovery after the network becomes available again.
        } else {
            Issue.record("Synchronization did not recover after the network error")
        }

        journal.add(
            Encounter(
                firstName: "Compte isolé",
                date: Date(),
                city: "Paris",
                rating: 3,
                note: "local",
                pinOnMap: false
            )
        )
        await synchronization.accountChanged(to: otherUID)

        #expect(synchronization.requiresAccountDecision)
        #expect(!synchronization.isEnabled)
        #expect(remote.recordCount(uid: otherUID) == 0)
    }

    @Test("Add, automatically share the key, edit, restart, delete, and synchronize attachments")
    func completeRoundTrip() async throws {
        let uid = "sync-test-\(UUID().uuidString)"
        let keyManager = SyncKeyManager()
        let remote = IntegrationSyncService()
        let attachments = IntegrationAttachmentService()
        let firstStorage = IntegrationMemorySecureStorage()
        let secondStorage = IntegrationMemorySecureStorage()
        let firstDefaults = makeDefaults()
        let secondDefaults = makeDefaults()
        let firstStateDirectory = temporaryDirectory()
        let secondStateDirectory = temporaryDirectory()

        defer {
            try? keyManager.removeKey(for: uid)
            firstDefaults.removePersistentDomain(forName: firstDefaultsSuite(firstDefaults))
            secondDefaults.removePersistentDomain(forName: firstDefaultsSuite(secondDefaults))
            try? FileManager.default.removeItem(at: firstStateDirectory)
            try? FileManager.default.removeItem(at: secondStateDirectory)
        }

        let originalPhoto = Data("photo-original".utf8)
        let encounterID = UUID()
        let firstJournal = makeJournal(storage: firstStorage)
        firstJournal.add(
            Encounter(
                id: encounterID,
                firstName: "Alex",
                date: Date(timeIntervalSince1970: 1_700_000_000),
                context: .friends,
                city: "Paris",
                rating: 4,
                note: "Créé sur iPhone",
                pinOnMap: false,
                photoDataBase64: originalPhoto.base64EncodedString()
            )
        )

        let firstSync = SynchronizationViewModel(
            encounterViewModel: firstJournal,
            service: remote,
            keyManager: keyManager,
            stateStore: SyncLocalStateStore(directory: firstStateDirectory),
            attachmentService: attachments,
            defaults: firstDefaults
        )
        await firstSync.accountChanged(to: uid)
        await firstSync.prepareSynchronization()
        _ = try #require(firstSync.recoveryCodeToDisplay)
        await firstSync.confirmRecoveryCodeSaved()

        #expect(firstSync.isEnabled)
        #expect(remote.activeRecordCount == 2)
        #expect(attachments.objectCount == 2)

        let secondJournal = makeJournal(storage: secondStorage)
        let secondSync = SynchronizationViewModel(
            encounterViewModel: secondJournal,
            service: remote,
            keyManager: keyManager,
            stateStore: SyncLocalStateStore(directory: secondStateDirectory),
            attachmentService: attachments,
            defaults: secondDefaults
        )
        await secondSync.accountChanged(to: uid)
        #expect(secondSync.isEnabled)
        #expect(!secondSync.requiresRecoveryCode)

        let downloaded = try #require(secondJournal.encounters.first)
        #expect(downloaded.id == encounterID)
        #expect(downloaded.note == "Créé sur iPhone")
        #expect(downloaded.date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(downloaded.photoDataBase64 == originalPhoto.base64EncodedString())
        #expect(remote.deletedRecordCount == 0)

        let editedPhoto = Data("photo-modifiée".utf8)
        var edited = downloaded
        edited.note = "Modifié sur iPad"
        edited.photoDataBase64 = editedPhoto.base64EncodedString()
        secondJournal.update(edited)
        await secondSync.synchronizeNow()
        await firstSync.synchronizeNow()

        let receivedEdit = try #require(firstJournal.encounters.first)
        #expect(receivedEdit.note == "Modifié sur iPad")
        #expect(receivedEdit.photoDataBase64 == editedPhoto.base64EncodedString())
        #expect(attachments.objectCount == 2)

        let restartedFirstJournal = makeJournal(storage: firstStorage)
        let persisted = try #require(restartedFirstJournal.encounters.first)
        #expect(persisted.id == encounterID)
        #expect(persisted.note == "Modifié sur iPad")
        #expect(persisted.photoDataBase64 == editedPhoto.base64EncodedString())

        secondJournal.delete(edited)
        await secondSync.synchronizeNow()
        await firstSync.synchronizeNow()

        #expect(firstJournal.encounters.isEmpty)
        #expect(secondJournal.encounters.isEmpty)
        #expect(remote.activeRecordCount == 0)
        #expect(remote.deletedRecordCount == 2)
        #expect(attachments.objectCount == 0)

        let restartedAfterDeletion = makeJournal(storage: firstStorage)
        #expect(restartedAfterDeletion.encounters.isEmpty)
    }

    @Test("Journal data synchronizes without Storage while photos remain local")
    func firestoreOnlyRoundTrip() async throws {
        let uid = "sync-firestore-only-\(UUID().uuidString)"
        let keyManager = SyncKeyManager()
        let remote = IntegrationSyncService()
        let firstDefaults = makeDefaults()
        let secondDefaults = makeDefaults()
        let firstStateDirectory = temporaryDirectory()
        let secondStateDirectory = temporaryDirectory()
        let firstJournal = makeJournal(storage: IntegrationMemorySecureStorage())
        let secondJournal = makeJournal(storage: IntegrationMemorySecureStorage())
        let localPhoto = Data("local-only-photo".utf8).base64EncodedString()

        defer {
            try? keyManager.removeKey(for: uid)
            firstDefaults.removePersistentDomain(forName: firstDefaultsSuite(firstDefaults))
            secondDefaults.removePersistentDomain(forName: firstDefaultsSuite(secondDefaults))
            try? FileManager.default.removeItem(at: firstStateDirectory)
            try? FileManager.default.removeItem(at: secondStateDirectory)
        }

        firstJournal.add(Encounter(
            firstName: "Alex",
            date: Date(timeIntervalSince1970: 1_700_000_000),
            city: "Paris",
            rating: 4,
            note: "Créé sur iPhone",
            pinOnMap: false,
            photoDataBase64: localPhoto
        ))

        let firstSync = SynchronizationViewModel(
            encounterViewModel: firstJournal,
            service: remote,
            keyManager: keyManager,
            stateStore: SyncLocalStateStore(directory: firstStateDirectory),
            defaults: firstDefaults
        )
        await firstSync.accountChanged(to: uid)
        await firstSync.prepareSynchronization()

        let secondSync = SynchronizationViewModel(
            encounterViewModel: secondJournal,
            service: remote,
            keyManager: keyManager,
            stateStore: SyncLocalStateStore(directory: secondStateDirectory),
            defaults: secondDefaults
        )
        await secondSync.accountChanged(to: uid)

        var downloaded = try #require(secondJournal.encounters.first)
        #expect(downloaded.note == "Créé sur iPhone")
        #expect(downloaded.date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(downloaded.photoDataBase64.isEmpty)

        downloaded.date = Date(timeIntervalSince1970: 1_700_000_000_000)
        secondJournal.update(downloaded)
        await secondSync.synchronizeNow()
        downloaded = try #require(secondJournal.encounters.first)
        #expect(downloaded.date == Date(timeIntervalSince1970: 1_700_000_000))

        try await Task.sleep(for: .milliseconds(500))

        downloaded.note = "Modifié sur iPad"
        secondJournal.update(downloaded)
        await secondSync.synchronizeNow()
        await firstSync.synchronizeNow()

        let updatedOnPhone = try #require(firstJournal.encounters.first)
        #expect(updatedOnPhone.note == "Modifié sur iPad")
        #expect(updatedOnPhone.photoDataBase64 == localPhoto)
    }

    private func makeJournal(storage: IntegrationMemorySecureStorage) -> EncounterViewModel {
        let defaults = makeDefaults()
        let manager = DataMigrationManager(
            secureStorage: storage,
            userDefaults: defaults,
            legacySaveKey: "legacy"
        )
        return EncounterViewModel(migrationManager: manager)
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "BodyX.SyncIntegration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(suite, forKey: "__testSuite")
        defaults.removeObject(forKey: "legacy")
        return defaults
    }

    private func firstDefaultsSuite(_ defaults: UserDefaults) -> String {
        defaults.string(forKey: "__testSuite") ?? ""
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("BodyXSyncTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }
}

@MainActor
private final class IntegrationSyncService: SyncService {
    private var envelopeByUID: [String: SyncKeyEnvelope] = [:]
    private var recordsByUID: [String: [String: EncryptedSyncDocument]] = [:]
    var fetchError: SyncServiceError?

    var activeRecordCount: Int {
        recordsByUID.values.flatMap(\.values).filter { !$0.isDeleted }.count
    }

    var deletedRecordCount: Int {
        recordsByUID.values.flatMap(\.values).filter(\.isDeleted).count
    }

    func keyEnvelope(uid: String) async throws -> SyncKeyEnvelope? {
        envelopeByUID[uid]
    }

    func saveKeyEnvelope(_ envelope: SyncKeyEnvelope, uid: String) async throws {
        if envelopeByUID[uid] == nil {
            envelopeByUID[uid] = envelope
        }
    }

    func fetchRecords(uid: String) async throws -> [EncryptedSyncDocument] {
        if let fetchError {
            throw fetchError
        }
        return Array(recordsByUID[uid, default: [:]].values)
    }

    func recordCount(uid: String) -> Int {
        recordsByUID[uid, default: [:]].count
    }

    func writeRecords(_ records: [EncryptedSyncDocument], uid: String) async throws {
        var stored = recordsByUID[uid, default: [:]]
        for record in records {
            let expectedPreviousRevision = record.revision - 1
            if let existing = stored[record.documentID] {
                guard existing.revision == expectedPreviousRevision else {
                    throw SyncServiceError.conflict
                }
            } else {
                guard expectedPreviousRevision == 0 else {
                    throw SyncServiceError.conflict
                }
            }
            stored[record.documentID] = record
        }
        recordsByUID[uid] = stored
    }
}

@MainActor
private final class IntegrationAttachmentService: EncryptedAttachmentService {
    private var objects: [String: Data] = [:]
    private let crypto = SyncAttachmentCrypto()

    var objectCount: Int { objects.count }

    func upload(
        plaintext: Data,
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws {
        objects[path(kind: kind, localID: localID, digest: contentDigest, uid: uid, key: key)] =
            try crypto.encryptContent(
                plaintext,
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                key: key
            )
    }

    func download(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws -> Data? {
        guard let encrypted = objects[
            path(kind: kind, localID: localID, digest: contentDigest, uid: uid, key: key)
        ] else {
            return nil
        }
        return try crypto.decryptContent(
            encrypted,
            kind: kind,
            localID: localID,
            contentDigest: contentDigest,
            key: key
        )
    }

    func delete(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws {
        objects.removeValue(
            forKey: path(kind: kind, localID: localID, digest: contentDigest, uid: uid, key: key)
        )
    }

    private func path(
        kind: SyncRecordKind,
        localID: UUID,
        digest: Data,
        uid: String,
        key: SymmetricKey
    ) -> String {
        "\(uid)/\(crypto.contentAddress(kind: kind, localID: localID, contentDigest: digest, key: key))"
    }
}

private final class IntegrationMemorySecureStorage: SecureStorageProviding {
    var encryptedData: Data?

    var hasEncryptedData: Bool {
        encryptedData != nil
    }

    func saveEncodedData(_ data: Data) throws {
        encryptedData = data
    }

    func loadDecryptedData() throws -> Data? {
        encryptedData
    }

    func createManualRecoveryBackup() throws -> URL? {
        nil
    }

    func restoreAutomaticBackup() throws {}

    func deleteAllLocalJournalData() throws {
        encryptedData = nil
    }
}
