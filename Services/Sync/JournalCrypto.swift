import Foundation
import CryptoKit
import Security

/// Chiffrement de bout en bout du journal. Tout ce qui quitte l'appareil passe ici :
/// le serveur ne voit jamais ni la clé du journal ni une rencontre en clair.
///
/// - La clé du journal (256 bits) est aléatoire et vit dans le Keychain de l'appareil.
/// - Pour ajouter un appareil, elle est « enveloppée » par une clé dérivée du
///   code de récupération (160 bits d'entropie) et stockée côté serveur.
/// - Chaque enregistrement est chiffré en AES-256-GCM, lié à son identifiant :
///   un enregistrement ne peut pas être rejoué à la place d'un autre.
nonisolated enum JournalCrypto {
    enum CryptoError: Error, Equatable {
        case invalidRecoveryCode
        case decryptionFailed
        case randomFailure
    }

    static let kdfInfo = "bodyx-key-v1"

    // MARK: Clé du journal

    static func generateJournalKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    // MARK: Code de récupération

    /// Alphabet Crockford (sans I, L, O, U) : lisible et dicté sans ambiguïté.
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// 20 octets aléatoires affichés en 8 groupes de 4 caractères (ex. `A1B2-C3D4-…`).
    static func generateRecoveryCode() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 20)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw CryptoError.randomFailure
        }
        return format(encode(Data(bytes)))
    }

    /// Accepte minuscules, espaces et tirets ; renvoie les 20 octets du code.
    static func decodeRecoveryCode(_ input: String) throws -> Data {
        var normalized = input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        normalized = normalized
            .replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1")
        guard normalized.count == 32 else { throw CryptoError.invalidRecoveryCode }
        var bits = 0, value = 0
        var out = Data()
        for char in normalized {
            guard let index = alphabet.firstIndex(of: char) else { throw CryptoError.invalidRecoveryCode }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return out
    }

    private static func encode(_ data: Data) -> String {
        var result = ""
        var bits = 0, value = 0
        for byte in data {
            value = (value << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                result.append(alphabet[(value >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { result.append(alphabet[(value << (5 - bits)) & 31]) }
        return result
    }

    private static func format(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 4).map { start in
            let s = code.index(code.startIndex, offsetBy: start)
            let e = code.index(s, offsetBy: min(4, code.count - start))
            return String(code[s..<e])
        }.joined(separator: "-")
    }

    // MARK: Enveloppe de la clé

    struct WrappedKey: Equatable {
        let wrappedKey: Data
        let salt: Data
    }

    static func wrap(_ key: SymmetricKey, recoveryCode: String, userID: String) throws -> WrappedKey {
        var salt = Data(count: 32)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard status == errSecSuccess else { throw CryptoError.randomFailure }
        let kek = try keyEncryptionKey(recoveryCode: recoveryCode, salt: salt)
        let keyData = key.withUnsafeBytes { Data($0) }
        let sealed = try AES.GCM.seal(keyData, using: kek, authenticating: Data(userID.lowercased().utf8))
        guard let combined = sealed.combined else { throw CryptoError.randomFailure }
        return WrappedKey(wrappedKey: combined, salt: salt)
    }

    static func unwrap(_ wrapped: WrappedKey, recoveryCode: String, userID: String) throws -> SymmetricKey {
        let kek = try keyEncryptionKey(recoveryCode: recoveryCode, salt: wrapped.salt)
        do {
            let box = try AES.GCM.SealedBox(combined: wrapped.wrappedKey)
            let data = try AES.GCM.open(box, using: kek, authenticating: Data(userID.lowercased().utf8))
            guard data.count == 32 else { throw CryptoError.decryptionFailed }
            return SymmetricKey(data: data)
        } catch let error as CryptoError {
            throw error
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    private static func keyEncryptionKey(recoveryCode: String, salt: Data) throws -> SymmetricKey {
        let secret = try decodeRecoveryCode(recoveryCode)
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt,
                                      info: Data(kdfInfo.utf8), outputByteCount: 32)
    }

    // MARK: Enregistrements

    /// `nonce (12) ‖ données chiffrées ‖ tag (16)`.
    static func seal(_ plaintext: Data, recordID: UUID, kind: String, key: SymmetricKey) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: aad(recordID, kind))
        guard let combined = sealed.combined else { throw CryptoError.randomFailure }
        return combined
    }

    static func open(_ payload: Data, recordID: UUID, kind: String, key: SymmetricKey) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: payload)
            return try AES.GCM.open(box, using: key, authenticating: aad(recordID, kind))
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    private static func aad(_ id: UUID, _ kind: String) -> Data {
        Data("\(kind):\(id.uuidString.lowercased())".utf8)
    }
}
