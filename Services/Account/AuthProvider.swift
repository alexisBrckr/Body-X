import Foundation

/// Frontière avec le backend d'authentification (Supabase). Le reste de l'app
/// ne parle qu'à ce protocole, via `SessionCoordinator`.
nonisolated protocol AuthProvider: Sendable {
    /// Compte de la session enregistrée, lu localement (sans réseau).
    func restoredAccount() async -> AccountInfo?
    func signIn(email: String, password: String) async throws -> AccountInfo
    func createAccount(email: String, password: String) async throws -> AccountInfo
    func signInWithApple(idToken: String, nonce: String) async throws -> AccountInfo
    func sendPasswordReset(email: String) async throws
    func signOut() async throws
    /// Changements de session venant du serveur (jeton expiré, compte supprimé ailleurs…).
    /// Émet `nil` quand la session n'existe plus.
    func accountChanges() -> AsyncStream<AccountInfo?>
}
