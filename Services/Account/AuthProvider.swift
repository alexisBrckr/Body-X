import Foundation

/// Frontière avec le backend d'authentification (Supabase). Le reste de l'app
/// ne parle qu'à ce protocole, via `SessionCoordinator`.
nonisolated protocol AuthProvider: Sendable {
    /// Compte de la session enregistrée, lu localement (sans réseau).
    func restoredAccount() async -> AccountInfo?
    func signIn(email: String, password: String) async throws -> AccountInfo
    func createAccount(email: String, password: String) async throws -> AccountInfo
    func signInWithApple(idToken: String, nonce: String) async throws -> AccountInfo
    /// Connexion OAuth (Google) par PKCE : `authenticate` ouvre l'URL dans une feuille
    /// système et renvoie l'URL de rappel reçue.
    func signInWithOAuth(provider: String, redirectURL: URL,
                         authenticate: @MainActor (URL) async throws -> URL) async throws -> AccountInfo
    /// Jeton d'accès valide (renouvelé si besoin) pour appeler l'API du backend.
    func accessToken() async throws -> String
    /// Supprime définitivement le compte et ses données côté serveur (le journal local n'est pas touché).
    func deleteAccount() async throws
    func sendPasswordReset(email: String) async throws
    func signOut() async throws
    /// Changements de session venant du serveur (jeton expiré, compte supprimé ailleurs…).
    /// Émet `nil` quand la session n'existe plus.
    func accountChanges() -> AsyncStream<AccountInfo?>
}
