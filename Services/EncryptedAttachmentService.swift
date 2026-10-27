import CryptoKit
import Foundation

enum SyncAttachmentError: Error, Equatable {
    case unavailable
    case invalidCiphertext
    case payloadTooLarge
    case network
    case unauthenticated
    case permissionDenied
    case operationFailed
}

protocol EncryptedAttachmentService: AnyObject {
    func upload(
        plaintext: Data,
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws

    func download(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws -> Data?

    func delete(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws
}

struct SyncAttachmentCrypto {
    static let maximumPlaintextSize = 24 * 1024 * 1024

    func contentAddress(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        key: SymmetricKey
    ) -> String {
        var input = Data("attachment:\(kind.rawValue):\(localID.uuidString.lowercased()):".utf8)
        input.append(contentDigest)
        return HMAC<SHA256>.authenticationCode(for: input, using: key)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    func encryptContent(
        _ plaintext: Data,
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        key: SymmetricKey
    ) throws -> Data {
        guard plaintext.count <= Self.maximumPlaintextSize else {
            throw SyncAttachmentError.payloadTooLarge
        }
        let identifier = contentAddress(
            kind: kind,
            localID: localID,
            contentDigest: contentDigest,
            key: key
        )
        let sealedBox = try AES.GCM.seal(
            plaintext,
            using: key,
            authenticating: associatedData(identifier: identifier, kind: kind)
        )
        guard let combined = sealedBox.combined else {
            throw SyncAttachmentError.invalidCiphertext
        }
        return combined
    }

    func decryptContent(
        _ ciphertext: Data,
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        key: SymmetricKey
    ) throws -> Data {
        do {
            let identifier = contentAddress(
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                key: key
            )
            let sealedBox = try AES.GCM.SealedBox(combined: ciphertext)
            return try AES.GCM.open(
                sealedBox,
                using: key,
                authenticating: associatedData(identifier: identifier, kind: kind)
            )
        } catch {
            throw SyncAttachmentError.invalidCiphertext
        }
    }

    private func associatedData(identifier: String, kind: SyncRecordKind) -> Data {
        Data("bodyx-sync-attachment-v1|\(kind.rawValue)|\(identifier)".utf8)
    }
}

enum EncryptedAttachmentServiceFactory {
    static func makeDefault() -> (any EncryptedAttachmentService)? {
#if canImport(FirebaseStorage)
        FirebaseEncryptedAttachmentService()
#else
        nil
#endif
    }
}

#if canImport(FirebaseStorage)
import FirebaseStorage

final class FirebaseEncryptedAttachmentService: EncryptedAttachmentService {
    private let root: StorageReference
    private let crypto = SyncAttachmentCrypto()

    init(storage: Storage = Storage.storage()) {
        root = storage.reference()
    }

    func upload(
        plaintext: Data,
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws {
        let ciphertext = try crypto.encryptContent(
            plaintext,
            kind: kind,
            localID: localID,
            contentDigest: contentDigest,
            key: key
        )
        let metadata = StorageMetadata()
        metadata.contentType = "application/octet-stream"
        do {
            _ = try await reference(
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                uid: uid,
                key: key
            ).putDataAsync(ciphertext, metadata: metadata)
        } catch {
            throw Self.map(error)
        }
    }

    func download(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws -> Data? {
        do {
            let ciphertext = try await reference(
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                uid: uid,
                key: key
            ).data(maxSize: Int64(SyncAttachmentCrypto.maximumPlaintextSize + 64))
            return try crypto.decryptContent(
                ciphertext,
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                key: key
            )
        } catch let error as NSError
        where error.domain == StorageErrorDomain &&
            error.code == StorageErrorCode.objectNotFound.rawValue {
            return nil
        } catch let error as SyncAttachmentError {
            throw error
        } catch {
            throw Self.map(error)
        }
    }

    func delete(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) async throws {
        do {
            try await reference(
                kind: kind,
                localID: localID,
                contentDigest: contentDigest,
                uid: uid,
                key: key
            ).delete()
        } catch let error as NSError
        where error.domain == StorageErrorDomain &&
            error.code == StorageErrorCode.objectNotFound.rawValue {
            return
        } catch {
            throw Self.map(error)
        }
    }

    private func reference(
        kind: SyncRecordKind,
        localID: UUID,
        contentDigest: Data,
        uid: String,
        key: SymmetricKey
    ) -> StorageReference {
        let identifier = crypto.contentAddress(
            kind: kind,
            localID: localID,
            contentDigest: contentDigest,
            key: key
        )
        return root.child("privateSync/\(uid)/attachments/\(identifier)")
    }

    private static func map(_ error: Error) -> SyncAttachmentError {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return .network
        }
        guard nsError.domain == StorageErrorDomain else {
            return .operationFailed
        }
        switch nsError.code {
        case StorageErrorCode.retryLimitExceeded.rawValue:
            return .network
        case StorageErrorCode.unauthenticated.rawValue:
            return .unauthenticated
        case StorageErrorCode.unauthorized.rawValue:
            return .permissionDenied
        default:
            return .operationFailed
        }
    }
}
#endif
