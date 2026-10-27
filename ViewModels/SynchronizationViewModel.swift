import Foundation
import Observation
import CryptoKit
import OSLog

enum SynchronizationError: Error, Equatable {
    case accountRequired
    case recoveryRequired
    case conflictDetected
    case accountChanged
    case invalidPayload
}

@MainActor
@Observable
final class SynchronizationViewModel {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.bodyx.app",
        category: "EncryptedSynchronization"
    )
    private let encounterViewModel: EncounterViewModel
    private let service: any SyncService
    private let keyManager: SyncKeyManager
    private let stateStore: SyncLocalStateStore
    private var attachmentService: (any EncryptedAttachmentService)?
    private let synchronizesAttachments: Bool
    private let crypto = SyncCrypto()
    private let defaults: UserDefaults
    private var currentUID: String?
    private var automaticSyncTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var periodicSyncTask: Task<Void, Never>?
    private var retryAttempt = 0
    private var isSynchronizing = false
    private var needsAnotherSync = false
    private var pendingCreatedKey: CreatedSyncKey?

    private(set) var status: SyncStatus = .disabled
    private(set) var isEnabled = false
    private(set) var lastSuccessfulSync: Date?
    private(set) var recoveryCodeToDisplay: String?
    private(set) var requiresRecoveryCode = false
    private(set) var requiresAccountDecision = false

    init(
        encounterViewModel: EncounterViewModel,
        service: (any SyncService)? = nil,
        keyManager: SyncKeyManager = SyncKeyManager(),
        stateStore: SyncLocalStateStore = SyncLocalStateStore(),
        attachmentService: (any EncryptedAttachmentService)? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.encounterViewModel = encounterViewModel
        self.service = service ?? FirebaseEncryptedSyncService()
        self.keyManager = keyManager
        self.stateStore = stateStore
        self.attachmentService = attachmentService
        synchronizesAttachments = attachmentService != nil
        self.defaults = defaults
    }

    func accountChanged(to uid: String?) async {
        automaticSyncTask?.cancel()
        retryTask?.cancel()
        periodicSyncTask?.cancel()
        encounterViewModel.dataDidChangeHandler = nil
        currentUID = uid
        recoveryCodeToDisplay = nil
        requiresRecoveryCode = false
        requiresAccountDecision = false
        pendingCreatedKey = nil
        isSynchronizing = false
        needsAnotherSync = false

        guard let uid else {
            isEnabled = false
            status = .disabled
            return
        }

        if let ownerUID = defaults.string(forKey: journalOwnerUIDKey),
           ownerUID != uid,
           (!encounterViewModel.persons.isEmpty || !encounterViewModel.encounters.isEmpty) {
            isEnabled = false
            requiresAccountDecision = true
            status = .error(Self.message(for: SynchronizationError.accountChanged))
            return
        }

        let wasEnabledOnThisDevice = defaults.string(forKey: enabledUIDKey) == uid
        isEnabled = wasEnabledOnThisDevice
        do {
            if let key = try keyManager.loadKey(for: uid) {
                let hasRemoteConfiguration: Bool
                if wasEnabledOnThisDevice {
                    hasRemoteConfiguration = true
                } else {
                    hasRemoteConfiguration = try await service.keyEnvelope(uid: uid) != nil
                }
                guard hasRemoteConfiguration else {
                    isEnabled = false
                    status = .disabled
                    return
                }

                defaults.set(uid, forKey: enabledUIDKey)
                defaults.set(uid, forKey: journalOwnerUIDKey)
                isEnabled = true
                installAutomaticSync()
                status = .ready
                try await synchronize(uid: uid, key: key)
            } else if wasEnabledOnThisDevice,
                      try await service.keyEnvelope(uid: uid) != nil {
                requiresRecoveryCode = true
                status = .needsRecovery
            } else {
                isEnabled = false
                defaults.removeObject(forKey: enabledUIDKey)
                status = .disabled
            }
        } catch {
            handle(error)
        }
    }

    func prepareSynchronization() async {
        guard let uid = currentUID else {
            status = .error(Self.message(for: SynchronizationError.accountRequired))
            return
        }
        guard !isEnabled else { return }

        status = .syncing
        do {
            _ = try encounterViewModel.createManualRecoveryBackup()
            if try await service.keyEnvelope(uid: uid) != nil {
                if let key = try keyManager.loadKey(for: uid) {
                    defaults.set(uid, forKey: enabledUIDKey)
                    defaults.set(uid, forKey: journalOwnerUIDKey)
                    isEnabled = true
                    requiresRecoveryCode = false
                    installAutomaticSync()
                    try await synchronize(uid: uid, key: key)
                } else {
                    isEnabled = true
                    requiresRecoveryCode = true
                    defaults.set(uid, forKey: enabledUIDKey)
                    status = .needsRecovery
                }
                return
            }

            let created = try keyManager.createKey()
            try keyManager.storeKey(created.key, for: uid)
            try await service.saveKeyEnvelope(created.envelope, uid: uid)
            guard let storedEnvelope = try await service.keyEnvelope(uid: uid),
                  storedEnvelope.wrappedKey == created.envelope.wrappedKey else {
                throw SynchronizationError.recoveryRequired
            }

            defaults.set(uid, forKey: enabledUIDKey)
            defaults.set(uid, forKey: journalOwnerUIDKey)
            pendingCreatedKey = nil
            recoveryCodeToDisplay = created.recoveryCode
            isEnabled = true
            requiresRecoveryCode = false
            installAutomaticSync()
            try await synchronize(uid: uid, key: created.key)
        } catch {
            handle(error)
        }
    }

    func confirmRecoveryCodeSaved() async {
        if isEnabled, pendingCreatedKey == nil {
            recoveryCodeToDisplay = nil
            return
        }

        guard let uid = currentUID, let created = pendingCreatedKey else {
            status = .error(Self.message(for: SynchronizationError.recoveryRequired))
            return
        }

        status = .syncing
        do {
            try keyManager.storeKey(created.key, for: uid)
            try await service.saveKeyEnvelope(created.envelope, uid: uid)
            guard let storedEnvelope = try await service.keyEnvelope(uid: uid),
                  storedEnvelope.wrappedKey == created.envelope.wrappedKey else {
                throw SynchronizationError.recoveryRequired
            }

            defaults.set(uid, forKey: enabledUIDKey)
            defaults.set(uid, forKey: journalOwnerUIDKey)
            pendingCreatedKey = nil
            recoveryCodeToDisplay = nil
            isEnabled = true
            requiresRecoveryCode = false
            installAutomaticSync()
            try await synchronize(uid: uid, key: created.key)
        } catch {
            handle(error)
        }
    }

    func cancelPreparedSynchronization() {
        if isEnabled {
            recoveryCodeToDisplay = nil
            return
        }
        pendingCreatedKey = nil
        recoveryCodeToDisplay = nil
        status = .disabled
    }

    func recover(with recoveryCode: String) async {
        guard let uid = currentUID else {
            status = .error(Self.message(for: SynchronizationError.accountRequired))
            return
        }

        status = .syncing
        do {
            guard let envelope = try await service.keyEnvelope(uid: uid) else {
                throw SynchronizationError.recoveryRequired
            }
            let key = try keyManager.recoverKey(using: recoveryCode, envelope: envelope)
            try keyManager.storeKey(key, for: uid)
            defaults.set(uid, forKey: enabledUIDKey)
            defaults.set(uid, forKey: journalOwnerUIDKey)
            isEnabled = true
            requiresRecoveryCode = false
            installAutomaticSync()
            try await synchronize(uid: uid, key: key)
        } catch {
            requiresRecoveryCode = true
            handle(error)
        }
    }

    func synchronizeNow() async {
        guard isEnabled, let uid = currentUID else { return }
        if isSynchronizing {
            needsAnotherSync = true
            return
        }

        isSynchronizing = true
        defer { isSynchronizing = false }

        repeat {
            needsAnotherSync = false
            status = .syncing
            do {
                guard let key = try keyManager.loadKey(for: uid) else {
                    requiresRecoveryCode = true
                    status = .needsRecovery
                    return
                }
                try await synchronize(uid: uid, key: key)
            } catch {
                handle(error)
                return
            }
        } while needsAnotherSync && currentUID == uid && isEnabled
    }

    func disableSynchronization() {
        automaticSyncTask?.cancel()
        automaticSyncTask = nil
        retryTask?.cancel()
        retryTask = nil
        periodicSyncTask?.cancel()
        periodicSyncTask = nil
        retryAttempt = 0
        encounterViewModel.dataDidChangeHandler = nil
        defaults.removeObject(forKey: enabledUIDKey)
        isEnabled = false
        requiresRecoveryCode = false
        recoveryCodeToDisplay = nil
        pendingCreatedKey = nil
        status = .disabled
    }

    func authorizeLocalJournalForCurrentAccount() {
        guard let uid = currentUID else {
            status = .error(Self.message(for: SynchronizationError.accountRequired))
            return
        }
        do {
            _ = try encounterViewModel.createManualRecoveryBackup()
            defaults.set(uid, forKey: journalOwnerUIDKey)
            requiresAccountDecision = false
            status = .disabled
        } catch {
            status = .error(Self.message(for: error))
        }
    }

    func clearDisplayedRecoveryCode() {
        recoveryCodeToDisplay = nil
    }

    private func installAutomaticSync() {
        encounterViewModel.dataDidChangeHandler = { [weak self] in
            guard let self else { return }
            automaticSyncTask?.cancel()
            automaticSyncTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await self?.synchronizeNow()
            }
        }
        periodicSyncTask?.cancel()
        periodicSyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self, self.isEnabled else { return }
                await self.synchronizeNow()
            }
        }
    }

    private func synchronize(uid: String, key: SymmetricKey) async throws {
        guard currentUID == uid else { throw SynchronizationError.accountChanged }
        let localJournalIsEmpty = encounterViewModel.persons.isEmpty && encounterViewModel.encounters.isEmpty
        var localState: SyncLocalState
        do {
            localState = try stateStore.load(uid: uid, key: key)
        } catch SyncKeyError.decryptionFailed where localJournalIsEmpty {
            // An empty secondary device may have cached metadata encrypted by a
            // short-lived key created before iCloud Keychain finished merging.
            // Resetting only that metadata is safe; no journal entry is removed.
            try stateStore.remove(uid: uid)
            localState = SyncLocalState(ownerUID: uid)
        }
        let remoteDocuments = try await service.fetchRecords(uid: uid)
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteDocuments.map { ($0.documentID, $0) })

        let localPeople = Dictionary(uniqueKeysWithValues: encounterViewModel.persons.map { ($0.id, $0) })
        let localEncounters = Dictionary(uniqueKeysWithValues: encounterViewModel.encounters.map { ($0.id, $0) })
        var presentDocumentIDs = Set(
            localPeople.keys.map { crypto.documentID(kind: .person, localID: $0, key: key) } +
            localEncounters.keys.map { crypto.documentID(kind: .encounter, localID: $0, key: key) }
        )

        var incomingPeople: [Person] = []
        var incomingEncounters: [Encounter] = []
        var replacedPersonPhotoIDs = Set<UUID>()
        var replacedEncounterPhotoIDs = Set<UUID>()
        var deletedPersonIDs = Set<UUID>()
        var deletedEncounterIDs = Set<UUID>()
        var writes: [EncryptedSyncDocument] = []
        var uploads: [PendingAttachment] = []
        var deletions: [AttachmentReference] = []

        for person in localPeople.values {
            let photoData = synchronizesAttachments
                ? try decodedPhoto(person.photoDataBase64)
                : nil
            let photoDigest = photoData.map(Self.attachmentDigest)
            let payload = SyncPersonPayload(
                person: person,
                photoMetadataVersion: synchronizesAttachments ? 1 : nil,
                photoDigest: photoDigest
            )
            let legacyPayload = SyncPersonPayload(person: person)
            let documentID = crypto.documentID(kind: .person, localID: person.id, key: key)
            let previousAttachment = localState.records[documentID]?.attachmentDigest
            let didWrite = try await reconcile(
                payload: payload,
                legacyDigest: try crypto.digest(legacyPayload, key: key),
                attachmentDigest: photoDigest,
                kind: .person,
                localID: person.id,
                key: key,
                state: &localState,
                remoteByID: remoteByID,
                writes: &writes,
                applyRemote: { envelope in
                    guard let data = envelope.payload else { throw SynchronizationError.invalidPayload }
                    let decoded = try payloadDecoder.decode(SyncPersonPayload.self, from: data)
                    let photo = try await self.resolvePhoto(
                        metadataVersion: decoded.photoMetadataVersion,
                        digest: decoded.photoDigest,
                        fallback: person.photoDataBase64,
                        kind: .person,
                        localID: person.id,
                        uid: uid,
                        key: key
                    )
                    incomingPeople.append(decoded.person(photoDataBase64: photo.base64))
                    if photo.replacesExisting {
                        replacedPersonPhotoIDs.insert(person.id)
                    }
                    return decoded.photoMetadataVersion == 1
                        ? decoded.photoDigest
                        : previousAttachment
                },
                applyRemoteDeletion: {
                    deletedPersonIDs.insert(person.id)
                }
            )
            if didWrite, let photoData, let photoDigest {
                uploads.append(PendingAttachment(
                    kind: .person,
                    localID: person.id,
                    digest: photoDigest,
                    data: photoData
                ))
            }
            appendObsoleteAttachment(
                previous: previousAttachment,
                current: localState.records[documentID]?.attachmentDigest,
                kind: .person,
                localID: person.id,
                to: &deletions
            )
        }

        for encounter in localEncounters.values {
            let photoData = synchronizesAttachments
                ? try decodedPhoto(encounter.photoDataBase64)
                : nil
            let photoDigest = photoData.map(Self.attachmentDigest)
            let payload = SyncEncounterPayload(
                encounter: encounter,
                photoMetadataVersion: synchronizesAttachments ? 1 : nil,
                photoDigest: photoDigest
            )
            let legacyPayload = SyncEncounterPayload(encounter: encounter)
            let documentID = crypto.documentID(kind: .encounter, localID: encounter.id, key: key)
            let previousAttachment = localState.records[documentID]?.attachmentDigest

            // Versions prior to the date-decoding fix interpreted milliseconds
            // as Apple's reference-date seconds, producing years such as 58819.
            // If the encrypted remote record still exists, restore its original
            // date without touching the local-only photo.
            if Self.isImplausibleSyncedDate(encounter.date),
               let remote = remoteByID[documentID] {
                let envelope = try crypto.decrypt(remote, key: key)
                if !envelope.isDeleted, let data = envelope.payload {
                    let decoded = try payloadDecoder.decode(SyncEncounterPayload.self, from: data)
                    let photo = try await resolvePhoto(
                        metadataVersion: decoded.photoMetadataVersion,
                        digest: decoded.photoDigest,
                        fallback: encounter.photoDataBase64,
                        kind: .encounter,
                        localID: encounter.id,
                        uid: uid,
                        key: key
                    )
                    incomingEncounters.append(decoded.encounter(photoDataBase64: photo.base64))
                    localState.records[documentID] = SyncRecordState(
                        kind: .encounter,
                        localID: encounter.id,
                        revision: envelope.revision,
                        localDigest: Data(HMAC<SHA256>.authenticationCode(for: data, using: key)),
                        remoteModifiedAt: envelope.modifiedAt,
                        isDeleted: false,
                        attachmentDigest: synchronizesAttachments ? decoded.photoDigest : nil
                    )
                    continue
                }
            }
            let didWrite = try await reconcile(
                payload: payload,
                legacyDigest: try crypto.digest(legacyPayload, key: key),
                attachmentDigest: photoDigest,
                kind: .encounter,
                localID: encounter.id,
                key: key,
                state: &localState,
                remoteByID: remoteByID,
                writes: &writes,
                applyRemote: { envelope in
                    guard let data = envelope.payload else { throw SynchronizationError.invalidPayload }
                    let decoded = try payloadDecoder.decode(SyncEncounterPayload.self, from: data)
                    let photo = try await self.resolvePhoto(
                        metadataVersion: decoded.photoMetadataVersion,
                        digest: decoded.photoDigest,
                        fallback: encounter.photoDataBase64,
                        kind: .encounter,
                        localID: encounter.id,
                        uid: uid,
                        key: key
                    )
                    incomingEncounters.append(decoded.encounter(photoDataBase64: photo.base64))
                    if photo.replacesExisting {
                        replacedEncounterPhotoIDs.insert(encounter.id)
                    }
                    return decoded.photoMetadataVersion == 1
                        ? decoded.photoDigest
                        : previousAttachment
                },
                applyRemoteDeletion: {
                    deletedEncounterIDs.insert(encounter.id)
                }
            )
            if didWrite, let photoData, let photoDigest {
                uploads.append(PendingAttachment(
                    kind: .encounter,
                    localID: encounter.id,
                    digest: photoDigest,
                    data: photoData
                ))
            }
            appendObsoleteAttachment(
                previous: previousAttachment,
                current: localState.records[documentID]?.attachmentDigest,
                kind: .encounter,
                localID: encounter.id,
                to: &deletions
            )
        }

        for (documentID, document) in remoteByID where localState.records[documentID] == nil {
            let envelope = try crypto.decrypt(document, key: key)
            if envelope.isDeleted {
                localState.records[documentID] = SyncRecordState(
                    kind: envelope.kind,
                    localID: envelope.localID,
                    revision: envelope.revision,
                    localDigest: nil,
                    remoteModifiedAt: envelope.modifiedAt,
                    isDeleted: true
                )
                continue
            }

            switch envelope.kind {
            case .person:
                guard let data = envelope.payload else { throw SynchronizationError.invalidPayload }
                let payload = try payloadDecoder.decode(SyncPersonPayload.self, from: data)
                let photo = try await resolvePhoto(
                    metadataVersion: payload.photoMetadataVersion,
                    digest: payload.photoDigest,
                    fallback: localPeople[payload.id]?.photoDataBase64 ?? "",
                    kind: .person,
                    localID: payload.id,
                    uid: uid,
                    key: key
                )
                incomingPeople.append(payload.person(photoDataBase64: photo.base64))
                if photo.replacesExisting {
                    replacedPersonPhotoIDs.insert(payload.id)
                }
                presentDocumentIDs.insert(documentID)
                localState.records[documentID] = SyncRecordState(
                    kind: .person,
                    localID: payload.id,
                    revision: envelope.revision,
                    localDigest: try crypto.digest(payload, key: key),
                    remoteModifiedAt: envelope.modifiedAt,
                    isDeleted: false,
                    attachmentDigest: payload.photoMetadataVersion == 1 ? payload.photoDigest : nil
                )
            case .encounter:
                guard let data = envelope.payload else { throw SynchronizationError.invalidPayload }
                let payload = try payloadDecoder.decode(SyncEncounterPayload.self, from: data)
                let photo = try await resolvePhoto(
                    metadataVersion: payload.photoMetadataVersion,
                    digest: payload.photoDigest,
                    fallback: localEncounters[payload.id]?.photoDataBase64 ?? "",
                    kind: .encounter,
                    localID: payload.id,
                    uid: uid,
                    key: key
                )
                incomingEncounters.append(payload.encounter(photoDataBase64: photo.base64))
                if photo.replacesExisting {
                    replacedEncounterPhotoIDs.insert(payload.id)
                }
                presentDocumentIDs.insert(documentID)
                localState.records[documentID] = SyncRecordState(
                    kind: .encounter,
                    localID: payload.id,
                    revision: envelope.revision,
                    localDigest: try crypto.digest(payload, key: key),
                    remoteModifiedAt: envelope.modifiedAt,
                    isDeleted: false,
                    attachmentDigest: payload.photoMetadataVersion == 1 ? payload.photoDigest : nil
                )
            case .profile:
                break
            }
        }

        for (documentID, recordState) in localState.records
        where !presentDocumentIDs.contains(documentID) && !recordState.isDeleted {
            let remote = remoteByID[documentID]
            if let remote, remote.revision > recordState.revision {
                if remote.isDeleted {
                    localState.records[documentID] = SyncRecordState(
                        kind: recordState.kind,
                        localID: recordState.localID,
                        revision: remote.revision,
                        localDigest: nil,
                        remoteModifiedAt: remote.modifiedAt,
                        isDeleted: true
                    )
                    continue
                }

                if recordState.kind == .person {
                    let isStillReferenced = localEncounters.values.contains {
                        $0.personId == recordState.localID
                    } || incomingEncounters.contains {
                        $0.personId == recordState.localID
                    }
                    if isStillReferenced {
                        let envelope = try crypto.decrypt(remote, key: key)
                        guard let data = envelope.payload else {
                            throw SynchronizationError.invalidPayload
                        }
                        let payload = try payloadDecoder.decode(SyncPersonPayload.self, from: data)
                        let existingPhoto = localPeople[recordState.localID]?.photoDataBase64 ?? ""
                        let photo = try await resolvePhoto(
                            metadataVersion: payload.photoMetadataVersion,
                            digest: payload.photoDigest,
                            fallback: existingPhoto,
                            kind: .person,
                            localID: recordState.localID,
                            uid: uid,
                            key: key
                        )
                        incomingPeople.append(payload.person(photoDataBase64: photo.base64))
                        presentDocumentIDs.insert(documentID)
                        localState.records[documentID] = SyncRecordState(
                            kind: .person,
                            localID: recordState.localID,
                            revision: envelope.revision,
                            localDigest: Data(HMAC<SHA256>.authenticationCode(for: data, using: key)),
                            remoteModifiedAt: envelope.modifiedAt,
                            isDeleted: false,
                            attachmentDigest: synchronizesAttachments ? payload.photoDigest : nil
                        )
                        continue
                    }
                    // A person that is not referenced by any local or incoming
                    // encounter is an orphan. It can be tombstoned safely even
                    // when another device only migrated its representation.
                } else {
                    Self.logger.error(
                        "Deletion conflict: kind=\(recordState.kind.rawValue, privacy: .public) localRevision=\(recordState.revision) remoteRevision=\(remote.revision) remoteDeleted=\(remote.isDeleted)"
                    )
                    throw SynchronizationError.conflictDetected
                }
            }
            let revision = max(recordState.revision, remote?.revision ?? 0) + 1
            let tombstone: SyncPersonPayload? = nil
            let encrypted = try crypto.encrypt(
                tombstone,
                kind: recordState.kind,
                localID: recordState.localID,
                revision: revision,
                modifiedAt: Date(),
                deviceID: localState.deviceID,
                isDeleted: true,
                key: key
            )
            writes.append(encrypted)
            if let digest = recordState.attachmentDigest {
                deletions.append(AttachmentReference(
                    kind: recordState.kind,
                    localID: recordState.localID,
                    digest: digest
                ))
            }
            localState.records[documentID] = SyncRecordState(
                kind: recordState.kind,
                localID: recordState.localID,
                revision: revision,
                localDigest: nil,
                remoteModifiedAt: encrypted.modifiedAt,
                isDeleted: true
            )
        }

        if !incomingPeople.isEmpty || !incomingEncounters.isEmpty ||
            !deletedPersonIDs.isEmpty || !deletedEncounterIDs.isEmpty {
            try encounterViewModel.mergeFromSync(
                persons: incomingPeople,
                encounters: incomingEncounters,
                deletedPersonIDs: deletedPersonIDs,
                deletedEncounterIDs: deletedEncounterIDs,
                replacedPersonPhotoIDs: replacedPersonPhotoIDs,
                replacedEncounterPhotoIDs: replacedEncounterPhotoIDs
            )
            try refreshLocalDigestsAfterMerge(
                personIDs: Set(incomingPeople.map(\.id)),
                encounterIDs: Set(incomingEncounters.map(\.id)),
                key: key,
                state: &localState
            )
        }

        guard currentUID == uid else { throw SynchronizationError.accountChanged }
        try await uploadAttachments(uploads, uid: uid, key: key)
        if !writes.isEmpty {
            try await service.writeRecords(writes, uid: uid)
        }
        try await deleteAttachments(deletions, uid: uid, key: key)

        localState.lastSuccessfulSync = Date()
        try stateStore.save(localState, key: key)
        lastSuccessfulSync = localState.lastSuccessfulSync
        retryTask?.cancel()
        retryTask = nil
        retryAttempt = 0
        status = .synchronized(localState.lastSuccessfulSync ?? Date())
    }

    private func handle(_ error: Error) {
        let nsError = error as NSError
        Self.logger.error(
            "Synchronization failed: type=\(String(reflecting: type(of: error)), privacy: .public) domain=\(nsError.domain, privacy: .public) code=\(nsError.code)"
        )
        if error as? SyncServiceError == .network ||
            error as? SyncAttachmentError == .network {
            status = .offline
            scheduleRetry()
        } else {
            status = .error(Self.message(for: error))
        }
    }

    private func scheduleRetry() {
        guard isEnabled, retryTask == nil else { return }
        let delay = min(15 * (1 << min(retryAttempt, 3)), 120)
        retryAttempt += 1
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            retryTask = nil
            await synchronizeNow()
        }
    }

    private struct PendingAttachment {
        let kind: SyncRecordKind
        let localID: UUID
        let digest: Data
        let data: Data
    }

    private struct AttachmentReference {
        let kind: SyncRecordKind
        let localID: UUID
        let digest: Data
    }

    private func decodedPhoto(_ base64: String) throws -> Data? {
        guard !base64.isEmpty else { return nil }
        guard let data = Data(base64Encoded: base64) else {
            throw SynchronizationError.invalidPayload
        }
        return data
    }

    private static func attachmentDigest(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    private static func isImplausibleSyncedDate(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        return !seconds.isFinite || abs(seconds) > 253_402_300_799
    }

    private var payloadDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    private func resolvePhoto(
        metadataVersion: Int?,
        digest: Data?,
        fallback: String,
        kind: SyncRecordKind,
        localID: UUID,
        uid: String,
        key: SymmetricKey
    ) async throws -> (base64: String, replacesExisting: Bool) {
        guard synchronizesAttachments else {
            return (fallback, false)
        }
        guard metadataVersion == 1 else {
            return (fallback, false)
        }
        guard let digest else {
            return ("", true)
        }
        guard let attachmentService = resolvedAttachmentService() else {
            throw SyncAttachmentError.unavailable
        }
        guard let data = try await attachmentService.download(
            kind: kind,
            localID: localID,
            contentDigest: digest,
            uid: uid,
            key: key
        ) else {
            throw SyncAttachmentError.unavailable
        }
        guard Self.attachmentDigest(data) == digest else {
            throw SyncAttachmentError.invalidCiphertext
        }
        return (data.base64EncodedString(), true)
    }

    private func uploadAttachments(
        _ uploads: [PendingAttachment],
        uid: String,
        key: SymmetricKey
    ) async throws {
        guard !uploads.isEmpty else { return }
        guard let attachmentService = resolvedAttachmentService() else {
            throw SyncAttachmentError.unavailable
        }
        for upload in uploads {
            try await attachmentService.upload(
                plaintext: upload.data,
                kind: upload.kind,
                localID: upload.localID,
                contentDigest: upload.digest,
                uid: uid,
                key: key
            )
        }
    }

    private func deleteAttachments(
        _ deletions: [AttachmentReference],
        uid: String,
        key: SymmetricKey
    ) async throws {
        guard !deletions.isEmpty else { return }
        guard let attachmentService = resolvedAttachmentService() else { return }
        for deletion in deletions {
            try await attachmentService.delete(
                kind: deletion.kind,
                localID: deletion.localID,
                contentDigest: deletion.digest,
                uid: uid,
                key: key
            )
        }
    }

    private func appendObsoleteAttachment(
        previous: Data?,
        current: Data?,
        kind: SyncRecordKind,
        localID: UUID,
        to deletions: inout [AttachmentReference]
    ) {
        guard let previous, previous != current else { return }
        deletions.append(AttachmentReference(
            kind: kind,
            localID: localID,
            digest: previous
        ))
    }

    private func refreshLocalDigestsAfterMerge(
        personIDs: Set<UUID>,
        encounterIDs: Set<UUID>,
        key: SymmetricKey,
        state: inout SyncLocalState
    ) throws {
        for personID in personIDs {
            guard let person = encounterViewModel.person(for: personID) else { continue }
            let photoDigest = synchronizesAttachments
                ? try decodedPhoto(person.photoDataBase64).map(Self.attachmentDigest)
                : nil
            let payload = SyncPersonPayload(
                person: person,
                photoMetadataVersion: synchronizesAttachments ? 1 : nil,
                photoDigest: photoDigest
            )
            let documentID = crypto.documentID(kind: .person, localID: personID, key: key)
            guard var record = state.records[documentID], !record.isDeleted else { continue }
            record.localDigest = try crypto.digest(payload, key: key)
            record.attachmentDigest = photoDigest
            state.records[documentID] = record
        }

        for encounterID in encounterIDs {
            guard let encounter = encounterViewModel.encounters.first(where: { $0.id == encounterID }) else {
                continue
            }
            let photoDigest = synchronizesAttachments
                ? try decodedPhoto(encounter.photoDataBase64).map(Self.attachmentDigest)
                : nil
            let payload = SyncEncounterPayload(
                encounter: encounter,
                photoMetadataVersion: synchronizesAttachments ? 1 : nil,
                photoDigest: photoDigest
            )
            let documentID = crypto.documentID(kind: .encounter, localID: encounterID, key: key)
            guard var record = state.records[documentID], !record.isDeleted else { continue }
            record.localDigest = try crypto.digest(payload, key: key)
            record.attachmentDigest = photoDigest
            state.records[documentID] = record
        }
    }

    private func resolvedAttachmentService() -> (any EncryptedAttachmentService)? {
        return attachmentService
    }

    private func reconcile<Payload: Encodable>(
        payload: Payload,
        legacyDigest: Data,
        attachmentDigest: Data?,
        kind: SyncRecordKind,
        localID: UUID,
        key: SymmetricKey,
        state: inout SyncLocalState,
        remoteByID: [String: EncryptedSyncDocument],
        writes: inout [EncryptedSyncDocument],
        applyRemote: (SyncRecordEnvelope) async throws -> Data?,
        applyRemoteDeletion: () -> Void
    ) async throws -> Bool {
        let documentID = crypto.documentID(kind: kind, localID: localID, key: key)
        let digest = try crypto.digest(payload, key: key)
        let previous = state.records[documentID]
        let remote = remoteByID[documentID]

        if previous == nil, let remote {
            let envelope = try crypto.decrypt(remote, key: key)
            guard !envelope.isDeleted, let remotePayload = envelope.payload else {
                Self.logger.error(
                    "New-local conflict with remote tombstone: kind=\(kind.rawValue, privacy: .public) remoteRevision=\(remote.revision)"
                )
                throw SynchronizationError.conflictDetected
            }
            let remoteDigest = Data(HMAC<SHA256>.authenticationCode(for: remotePayload, using: key))
            if remoteDigest == legacyDigest, remoteDigest != digest {
                let encrypted = try crypto.encrypt(
                    payload,
                    kind: kind,
                    localID: localID,
                    revision: envelope.revision + 1,
                    modifiedAt: Date(),
                    deviceID: state.deviceID,
                    isDeleted: false,
                    key: key
                )
                writes.append(encrypted)
                state.records[documentID] = SyncRecordState(
                    kind: kind,
                    localID: localID,
                    revision: encrypted.revision,
                    localDigest: digest,
                    remoteModifiedAt: encrypted.modifiedAt,
                    isDeleted: false,
                    attachmentDigest: attachmentDigest
                )
                return true
            }
            guard remoteDigest == digest else {
                Self.logger.error(
                    "New-local conflict with remote payload: kind=\(kind.rawValue, privacy: .public) remoteRevision=\(remote.revision) matchesLegacy=\(remoteDigest == legacyDigest)"
                )
                throw SynchronizationError.conflictDetected
            }
            state.records[documentID] = SyncRecordState(
                kind: kind,
                localID: localID,
                revision: envelope.revision,
                localDigest: digest,
                remoteModifiedAt: envelope.modifiedAt,
                isDeleted: false,
                attachmentDigest: attachmentDigest
            )
            return false
        }

        let localChanged = previous?.localDigest != digest
        let remoteChanged = remote.map { $0.revision > (previous?.revision ?? 0) } ?? false

        if localChanged && remoteChanged {
            Self.logger.error(
                "Sync conflict: kind=\(kind.rawValue, privacy: .public) localRevision=\(previous?.revision ?? 0) remoteRevision=\(remote?.revision ?? 0) remoteDeleted=\(remote?.isDeleted ?? false)"
            )
            throw SynchronizationError.conflictDetected
        }

        if remoteChanged, let remote {
            let envelope = try crypto.decrypt(remote, key: key)
            if envelope.isDeleted {
                applyRemoteDeletion()
                state.records[documentID] = SyncRecordState(
                    kind: kind,
                    localID: localID,
                    revision: envelope.revision,
                    localDigest: nil,
                    remoteModifiedAt: envelope.modifiedAt,
                    isDeleted: true
                )
            } else {
                let remoteAttachmentDigest = try await applyRemote(envelope)
                state.records[documentID] = SyncRecordState(
                    kind: kind,
                    localID: localID,
                    revision: envelope.revision,
                    localDigest: envelope.payload.map {
                        Data(HMAC<SHA256>.authenticationCode(for: $0, using: key))
                    },
                    remoteModifiedAt: envelope.modifiedAt,
                    isDeleted: false,
                    attachmentDigest: remoteAttachmentDigest
                )
            }
            return false
        }

        if localChanged || remote == nil {
            let revision = max(previous?.revision ?? 0, remote?.revision ?? 0) + 1
            let encrypted = try crypto.encrypt(
                payload,
                kind: kind,
                localID: localID,
                revision: revision,
                modifiedAt: Date(),
                deviceID: state.deviceID,
                isDeleted: false,
                key: key
            )
            writes.append(encrypted)
            state.records[documentID] = SyncRecordState(
                kind: kind,
                localID: localID,
                revision: revision,
                localDigest: digest,
                remoteModifiedAt: encrypted.modifiedAt,
                isDeleted: false,
                attachmentDigest: attachmentDigest
            )
            return true
        }
        return false
    }

    private var enabledUIDKey: String {
        "bodyx.sync.enabledUID"
    }

    private var journalOwnerUIDKey: String {
        "bodyx.sync.journalOwnerUID"
    }

    private static func message(for error: Error) -> String {
        switch error {
        case SyncKeyError.invalidRecoveryCode:
            return L10n.text(
                "La phrase de récupération est incorrecte.",
                "The recovery phrase is incorrect."
            )
        case SynchronizationError.conflictDetected:
            return L10n.text(
                "Des modifications concurrentes ont été détectées. Aucune version n’a été écrasée.",
                "Concurrent changes were detected. No version was overwritten."
            )
        case SyncServiceError.conflict:
            return L10n.text(
                "Une autre modification a été enregistrée pendant la synchronisation. Relance la synchronisation pour comparer les versions.",
                "Another change was saved during synchronization. Sync again to compare versions."
            )
        case SyncServiceError.network:
            return L10n.text("Synchronisation hors ligne.", "Synchronization is offline.")
        case SyncServiceError.unauthenticated:
            return L10n.text(
                "La session Firebase n’est plus valide. Reconnecte-toi puis réessaie.",
                "The Firebase session is no longer valid. Sign in again and retry."
            )
        case SyncServiceError.permissionDenied:
            return L10n.text(
                "Firebase a refusé la synchronisation. Vérifie les règles et App Check.",
                "Firebase denied synchronization. Check the rules and App Check."
            )
        case SyncAttachmentError.unauthenticated:
            return L10n.text(
                "La session Firebase n’est plus valide pour les photos. Reconnecte-toi puis réessaie.",
                "The Firebase session is no longer valid for photos. Sign in again and retry."
            )
        case SyncAttachmentError.permissionDenied:
            return L10n.text(
                "Firebase Storage a refusé la synchronisation des photos. Vérifie les règles et App Check.",
                "Firebase Storage denied photo synchronization. Check the rules and App Check."
            )
        case SyncAttachmentError.unavailable:
            return L10n.text(
                "Une photo chiffrée attendue est indisponible dans Firebase Storage.",
                "An expected encrypted photo is unavailable in Firebase Storage."
            )
        case SyncAttachmentError.invalidCiphertext:
            return L10n.text(
                "Une photo distante n’a pas pu être authentifiée ou déchiffrée.",
                "A remote photo could not be authenticated or decrypted."
            )
        case SyncAttachmentError.payloadTooLarge:
            return L10n.text(
                "Une photo dépasse la taille maximale autorisée pour la synchronisation.",
                "A photo exceeds the maximum size allowed for synchronization."
            )
        case SynchronizationError.accountRequired:
            return L10n.text("Connecte-toi pour activer la synchronisation.", "Sign in to enable synchronization.")
        case SynchronizationError.accountChanged:
            return L10n.text(
                "Ce journal local était associé à un autre compte. Aucun transfert automatique n’a été effectué.",
                "This local journal was associated with another account. No automatic transfer was performed."
            )
        default:
            return L10n.text(
                "La synchronisation chiffrée n’a pas pu être terminée.",
                "Encrypted synchronization could not be completed."
            )
        }
    }
}
