import CryptoKit
import Foundation
import Testing
@testable import Body_X

@Suite("Encrypted synchronization cryptography")
struct SyncCryptoTests {
    @Test("Encrypted record round-trips without exposing private text")
    func encryptedRoundTrip() throws {
        let key = SymmetricKey(size: .bits256)
        let crypto = SyncCrypto()
        let personID = UUID()
        let payload = SyncPersonPayload(
            person: Person(
                id: personID,
                firstName: "Nom très privé",
                age: 31,
                gender: .nonBinary,
                photoDataBase64: Data("private-photo".utf8).base64EncodedString(),
                customEmoji: "🌙"
            )
        )

        let document = try crypto.encrypt(
            payload,
            kind: .person,
            localID: personID,
            revision: 1,
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000),
            deviceID: UUID(),
            isDeleted: false,
            key: key
        )

        let ciphertext = try #require(document.ciphertext)
        #expect(ciphertext.range(of: Data("Nom très privé".utf8)) == nil)
        #expect(ciphertext.range(of: Data("private-photo".utf8)) == nil)

        let decrypted = try crypto.decrypt(document, key: key)
        let payloadData = try #require(decrypted.payload)
        let decoded = try JSONDecoder.syncDecoder.decode(SyncPersonPayload.self, from: payloadData)

        #expect(decoded.id == personID)
        #expect(decoded.firstName == "Nom très privé")
    }

    @Test("Ciphertext tampering is rejected")
    func tamperingIsRejected() throws {
        let key = SymmetricKey(size: .bits256)
        let crypto = SyncCrypto()
        let person = Person(firstName: "Alice")
        var document = try crypto.encrypt(
            SyncPersonPayload(person: person),
            kind: .person,
            localID: person.id,
            revision: 1,
            modifiedAt: Date(),
            deviceID: UUID(),
            isDeleted: false,
            key: key
        )

        var ciphertext = try #require(document.ciphertext)
        ciphertext[ciphertext.startIndex] ^= 0x01
        document = EncryptedSyncDocument(
            documentID: document.documentID,
            kind: document.kind,
            revision: document.revision,
            modifiedAt: document.modifiedAt,
            isDeleted: document.isDeleted,
            ciphertext: ciphertext
        )

        #expect(throws: SyncServiceError.decryptionFailed) {
            _ = try crypto.decrypt(document, key: key)
        }
    }

    @Test("Opaque identifiers are stable per key and isolated between keys")
    func opaqueIdentifiers() {
        let crypto = SyncCrypto()
        let id = UUID()
        let firstKey = SymmetricKey(size: .bits256)
        let secondKey = SymmetricKey(size: .bits256)

        let first = crypto.documentID(kind: .encounter, localID: id, key: firstKey)
        let repeated = crypto.documentID(kind: .encounter, localID: id, key: firstKey)
        let isolated = crypto.documentID(kind: .encounter, localID: id, key: secondKey)

        #expect(first == repeated)
        #expect(first != isolated)
        #expect(first.count == 64)
        #expect(!first.contains(id.uuidString.lowercased()))
    }

    @Test("Wrong key cannot decrypt a record")
    func wrongKeyRejected() throws {
        let crypto = SyncCrypto()
        let person = Person(firstName: "Private")
        let document = try crypto.encrypt(
            SyncPersonPayload(person: person),
            kind: .person,
            localID: person.id,
            revision: 1,
            modifiedAt: Date(),
            deviceID: UUID(),
            isDeleted: false,
            key: SymmetricKey(size: .bits256)
        )

        #expect(throws: SyncServiceError.decryptionFailed) {
            _ = try crypto.decrypt(document, key: SymmetricKey(size: .bits256))
        }
    }

    @Test("Private attachment round-trips and rejects a different key")
    func encryptedAttachment() throws {
        let crypto = SyncAttachmentCrypto()
        let key = SymmetricKey(size: .bits256)
        let localID = UUID()
        let original = Data("private image bytes".utf8)
        let digest = Data(SHA256.hash(data: original))
        let encrypted = try crypto.encryptContent(
            original,
            kind: .person,
            localID: localID,
            contentDigest: digest,
            key: key
        )

        #expect(encrypted.range(of: original) == nil)
        #expect(try crypto.decryptContent(
            encrypted,
            kind: .person,
            localID: localID,
            contentDigest: digest,
            key: key
        ) == original)
        #expect(throws: SyncAttachmentError.invalidCiphertext) {
            _ = try crypto.decryptContent(
                encrypted,
                kind: .person,
                localID: localID,
                contentDigest: digest,
                key: SymmetricKey(size: .bits256)
            )
        }

        let firstIdentifier = crypto.contentAddress(
            kind: .person,
            localID: localID,
            contentDigest: digest,
            key: key
        )
        let changedIdentifier = crypto.contentAddress(
            kind: .person,
            localID: localID,
            contentDigest: Data(SHA256.hash(data: Data("changed".utf8))),
            key: key
        )
        #expect(firstIdentifier != changedIdentifier)
    }
}

private extension JSONDecoder {
    static var syncDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}
