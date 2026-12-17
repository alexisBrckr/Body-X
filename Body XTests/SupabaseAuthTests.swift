import Foundation
import Testing
@testable import Body_X

@Suite("Supabase Auth (REST)")
struct SupabaseAuthTests {
    private let serverSession = """
    {"access_token":"at","refresh_token":"rt","expires_in":3600,"expires_at":1900000000,
     "user":{"id":"ABCD-1234","email":"a@example.test","email_confirmed_at":"2026-12-17T10:00:00Z",
             "app_metadata":{"provider":"email","providers":["email"]}}}
    """

    private func decode(_ json: String) throws -> StoredSession {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(StoredSession.self, from: Data(json.utf8))
    }

    @Test("Réponse serveur : compte, fournisseurs et expiration")
    func decodesServerSession() throws {
        let session = try decode(serverSession)
        #expect(session.account.uid == "abcd-1234")
        #expect(session.account.providers == ["email"])
        #expect(session.account.isEmailVerified)
        #expect(session.expiresAt == Date(timeIntervalSince1970: 1_900_000_000))
    }

    @Test("Stockage local : aller-retour sans changer l'expiration")
    func roundTrip() throws {
        let session = try decode(serverSession)
        let data = try JSONEncoder().encode(session)
        let restored = try JSONDecoder().decode(StoredSession.self, from: data)
        #expect(restored == session)
    }

    @Test("Codes d'erreur Supabase traduits")
    func errorMapping() {
        func map(_ code: String, _ status: Int = 400) -> AccountError {
            SupabaseAuthProvider.mapError(status: status, data: Data("{\"error_code\":\"\(code)\"}".utf8))
        }
        #expect(map("invalid_credentials") == .invalidCredentials)
        #expect(map("user_already_exists", 422) == .emailAlreadyInUse)
        #expect(map("weak_password", 422) == .weakPassword)
        #expect(map("autre", 500) == .unknown)
    }

    @Test("Configuration absente ou invalide : pas de compte proposé")
    func configRejectsInvalid() {
        #expect(SupabaseConfig(bundle: Bundle(for: BundleToken.self)) == nil)
    }
}

private final class BundleToken {}
