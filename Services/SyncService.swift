import Foundation
import CryptoKit
import FirebaseFirestore

enum SyncServiceError: Error, Equatable {
    case unauthenticated
    case invalidDocument
    case unsupportedSchema
    case encryptionFailed
    case decryptionFailed
    case ownerMismatch
    case payloadTooLarge
    case network
    case permissionDenied
    case conflict
    case operationFailed
}

protocol SyncService: AnyObject {
    func keyEnvelope(uid: String) async throws -> SyncKeyEnvelope?
    func saveKeyEnvelope(_ envelope: SyncKeyEnvelope, uid: String) async throws
    func fetchRecords(uid: String) async throws -> [EncryptedSyncDocument]
    func writeRecords(_ records: [EncryptedSyncDocument], uid: String) async throws
}

struct SyncCrypto {
    private static let context = "bodyx-sync-record-v1"

    func documentID(kind: SyncRecordKind, localID: UUID, key: SymmetricKey) -> String {
        let input = Data("\(kind.rawValue):\(localID.uuidString.lowercased())".utf8)
        return HMAC<SHA256>.authenticationCode(for: input, using: key)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    func digest<T: Encodable>(_ payload: T, key: SymmetricKey) throws -> Data {
        let encoded = try encoder.encode(payload)
        return Data(HMAC<SHA256>.authenticationCode(for: encoded, using: key))
    }

    func encrypt<T: Encodable>(
        _ payload: T?,
        kind: SyncRecordKind,
        localID: UUID,
        revision: Int,
        modifiedAt: Date,
        deviceID: UUID,
        isDeleted: Bool,
        key: SymmetricKey
    ) throws -> EncryptedSyncDocument {
        let documentID = documentID(kind: kind, localID: localID, key: key)
        let payloadData = try payload.map { try encoder.encode($0) }
        let envelope = SyncRecordEnvelope(
            schemaVersion: SyncRecordEnvelope.currentSchemaVersion,
            kind: kind,
            localID: localID,
            revision: revision,
            modifiedAt: modifiedAt,
            deviceID: deviceID,
            isDeleted: isDeleted,
            payload: payloadData
        )
        let plaintext = try encoder.encode(envelope)
        let box = try AES.GCM.seal(
            plaintext,
            using: key,
            authenticating: associatedData(documentID: documentID, kind: kind)
        )
        guard let ciphertext = box.combined else { throw SyncServiceError.encryptionFailed }
        guard ciphertext.count <= 850_000 else { throw SyncServiceError.payloadTooLarge }
        return EncryptedSyncDocument(
            documentID: documentID,
            kind: kind,
            revision: revision,
            modifiedAt: modifiedAt,
            isDeleted: isDeleted,
            ciphertext: ciphertext
        )
    }

    func decrypt(_ document: EncryptedSyncDocument, key: SymmetricKey) throws -> SyncRecordEnvelope {
        guard let ciphertext = document.ciphertext else {
            throw SyncServiceError.invalidDocument
        }
        do {
            let box = try AES.GCM.SealedBox(combined: ciphertext)
            let plaintext = try AES.GCM.open(
                box,
                using: key,
                authenticating: associatedData(documentID: document.documentID, kind: document.kind)
            )
            let envelope = try decoder.decode(SyncRecordEnvelope.self, from: plaintext)
            guard envelope.schemaVersion == SyncRecordEnvelope.currentSchemaVersion else {
                throw SyncServiceError.unsupportedSchema
            }
            guard envelope.kind == document.kind,
                  envelope.revision == document.revision,
                  envelope.isDeleted == document.isDeleted,
                  documentID(kind: envelope.kind, localID: envelope.localID, key: key) == document.documentID else {
                throw SyncServiceError.invalidDocument
            }
            return envelope
        } catch let error as SyncServiceError {
            throw error
        } catch {
            throw SyncServiceError.decryptionFailed
        }
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    private func associatedData(documentID: String, kind: SyncRecordKind) -> Data {
        Data("\(Self.context)|\(kind.rawValue)|\(documentID)".utf8)
    }
}

final class FirebaseEncryptedSyncService: SyncService {
    private static let conflictErrorDomain = "com.bodyx.sync.conflict"
    private let providedDatabase: Firestore?
    private lazy var database = providedDatabase ?? Firestore.firestore()
    private let pageSize = 200

    init(database: Firestore? = nil) {
        providedDatabase = database
    }

    func keyEnvelope(uid: String) async throws -> SyncKeyEnvelope? {
        do {
            let snapshot = try await configuration(uid: uid)
                .document("keyEnvelope")
                .getDocument()
            guard snapshot.exists else { return nil }
            guard let data = snapshot.data(),
                  data["version"] as? Int == SyncKeyEnvelope.currentVersion,
                  let kdf = data["kdf"] as? String,
                  let iterations = data["iterations"] as? Int,
                  let salt = data["salt"] as? Data,
                  let wrappedKey = data["wrappedKey"] as? Data,
                  let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() else {
                throw SyncServiceError.invalidDocument
            }
            return SyncKeyEnvelope(
                version: SyncKeyEnvelope.currentVersion,
                kdf: kdf,
                iterations: iterations,
                salt: salt,
                wrappedKey: wrappedKey,
                createdAt: createdAt
            )
        } catch let error as SyncServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func saveKeyEnvelope(_ envelope: SyncKeyEnvelope, uid: String) async throws {
        let reference = configuration(uid: uid).document("keyEnvelope")
        do {
            _ = try await database.runTransaction { transaction, errorPointer in
                do {
                    let snapshot = try transaction.getDocument(reference)
                    if snapshot.exists {
                        return nil
                    }
                    transaction.setData([
                        "ownerUID": uid,
                        "version": envelope.version,
                        "kdf": envelope.kdf,
                        "iterations": envelope.iterations,
                        "salt": envelope.salt,
                        "wrappedKey": envelope.wrappedKey,
                        "createdAt": Timestamp(date: envelope.createdAt)
                    ], forDocument: reference)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch {
            throw Self.map(error)
        }
    }

    func fetchRecords(uid: String) async throws -> [EncryptedSyncDocument] {
        var result: [EncryptedSyncDocument] = []
        var lastSnapshot: DocumentSnapshot?

        do {
            while true {
                var query: Query = records(uid: uid)
                    .order(by: FieldPath.documentID())
                    .limit(to: pageSize)
                if let lastSnapshot {
                    query = query.start(afterDocument: lastSnapshot)
                }
                let page = try await query.getDocuments(source: .server)
                for document in page.documents {
                    result.append(try makeRecord(document, expectedOwnerUID: uid))
                }
                guard page.documents.count == pageSize, let last = page.documents.last else {
                    break
                }
                lastSnapshot = last
            }
            return result
        } catch let error as SyncServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func writeRecords(_ records: [EncryptedSyncDocument], uid: String) async throws {
        guard records.allSatisfy({
            guard let ciphertext = $0.ciphertext else { return false }
            return ciphertext.count <= 850_000
        }) else {
            throw SyncServiceError.payloadTooLarge
        }
        do {
            for chunk in records.chunked(maxCount: 400) {
                _ = try await database.runTransaction { transaction, errorPointer in
                    do {
                        var pendingWrites: [(DocumentReference, [String: Any])] = []
                        for record in chunk {
                            guard let ciphertext = record.ciphertext else {
                                throw SyncServiceError.invalidDocument
                            }
                            let reference = self.records(uid: uid).document(record.documentID)
                            let snapshot = try transaction.getDocument(reference)
                            let expectedPreviousRevision = record.revision - 1
                            if snapshot.exists {
                                guard snapshot.data()?["revision"] as? Int == expectedPreviousRevision else {
                                    throw NSError(
                                        domain: Self.conflictErrorDomain,
                                        code: 1
                                    )
                                }
                            } else {
                                guard expectedPreviousRevision == 0 else {
                                    throw NSError(
                                        domain: Self.conflictErrorDomain,
                                        code: 1
                                    )
                                }
                            }
                            pendingWrites.append((reference, [
                                "ownerUID": uid,
                                "schemaVersion": SyncRecordEnvelope.currentSchemaVersion,
                                "kind": record.kind.rawValue,
                                "revision": record.revision,
                                "modifiedAt": Timestamp(date: record.modifiedAt),
                                "isDeleted": record.isDeleted,
                                "ciphertext": ciphertext,
                                "ciphertextSize": ciphertext.count
                            ]))
                        }
                        for (reference, data) in pendingWrites {
                            transaction.setData(data, forDocument: reference)
                        }
                        return nil
                    } catch {
                        errorPointer?.pointee = error as NSError
                        return nil
                    }
                }
            }
        } catch let error as SyncServiceError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    private func makeRecord(
        _ snapshot: QueryDocumentSnapshot,
        expectedOwnerUID: String
    ) throws -> EncryptedSyncDocument {
        let data = snapshot.data()
        guard data["ownerUID"] as? String == expectedOwnerUID,
              data["schemaVersion"] as? Int == SyncRecordEnvelope.currentSchemaVersion,
              let kindRaw = data["kind"] as? String,
              let kind = SyncRecordKind(rawValue: kindRaw),
              let revision = data["revision"] as? Int,
              revision > 0,
              let modifiedAt = (data["modifiedAt"] as? Timestamp)?.dateValue(),
              let isDeleted = data["isDeleted"] as? Bool,
              let ciphertext = data["ciphertext"] as? Data,
              ciphertext.count <= 850_000 else {
            throw SyncServiceError.invalidDocument
        }
        return EncryptedSyncDocument(
            documentID: snapshot.documentID,
            kind: kind,
            revision: revision,
            modifiedAt: modifiedAt,
            isDeleted: isDeleted,
            ciphertext: ciphertext
        )
    }

    private func root(uid: String) -> DocumentReference {
        database.collection("privateSync").document(uid)
    }

    private func configuration(uid: String) -> CollectionReference {
        root(uid: uid).collection("configuration")
    }

    private func records(uid: String) -> CollectionReference {
        root(uid: uid).collection("records")
    }

    static func map(_ error: Error) -> SyncServiceError {
        let nsError = error as NSError
        if nsError.domain == conflictErrorDomain {
            return .conflict
        }
        guard nsError.domain == FirestoreErrorDomain else {
            return .operationFailed
        }

        switch nsError.code {
        case FirestoreErrorCode.unavailable.rawValue,
             FirestoreErrorCode.deadlineExceeded.rawValue,
             FirestoreErrorCode.cancelled.rawValue:
            return .network
        case FirestoreErrorCode.unauthenticated.rawValue:
            return .unauthenticated
        case FirestoreErrorCode.permissionDenied.rawValue:
            return .permissionDenied
        case FirestoreErrorCode.invalidArgument.rawValue,
             FirestoreErrorCode.dataLoss.rawValue:
            return .invalidDocument
        default:
            return .operationFailed
        }
    }
}

private extension Array {
    func chunked(maxCount: Int) -> [[Element]] {
        guard maxCount > 0 else { return [self] }
        return stride(from: 0, to: count, by: maxCount).map { index in
            Array(self[index..<Swift.min(index + maxCount, count)])
        }
    }
}
