import Foundation
import Combine

/// Unique source de vérité de la session. Aucune vue n'interroge le backend directement.
///
/// Garanties d'isolation :
/// - `generation` augmente à chaque changement de session ; une tâche asynchrone
///   qui a démarré avant un changement voit son résultat ignoré.
/// - un journal rattaché au compte A n'est jamais associé au compte B.
/// - l'état de session ne bloque jamais l'ouverture du journal local.
@MainActor
final class SessionCoordinator: ObservableObject {
    @Published private(set) var state: SessionState = .unknown
    /// À utiliser comme `.id(generation)` pour recréer les ViewModels liés au compte.
    @Published private(set) var generation: Int = 0

    /// `false` quand la configuration Supabase est absente : aucune option de compte n'est affichée.
    let isAvailable: Bool

    private let provider: AuthProvider
    private let linkStore: AccountLinkStore
    private var observation: Task<Void, Never>?

    init(provider: AuthProvider, linkStore: AccountLinkStore, isAvailable: Bool = true) {
        self.provider = provider
        self.linkStore = linkStore
        self.isAvailable = isAvailable
    }

    /// Au lancement : lecture locale de la session, puis écoute des changements serveur.
    func start() async {
        guard observation == nil else { return }
        let restored = await provider.restoredAccount()
        apply(restored, signOutOnConflict: true)

        let stream = provider.accountChanges()
        observation = Task { [weak self] in
            for await account in stream {
                guard let self else { return }
                self.apply(account, signOutOnConflict: true)
            }
        }
    }

    // MARK: - Actions

    func signIn(email: String, password: String) async throws {
        let gen = generation
        let account = try await provider.signIn(email: email, password: password)
        try await finishSignIn(account, startedAt: gen)
    }

    func createAccount(email: String, password: String) async throws {
        let gen = generation
        let account = try await provider.createAccount(email: email, password: password)
        try await finishSignIn(account, startedAt: gen)
    }

    func signInWithApple(idToken: String, nonce: String) async throws {
        let gen = generation
        let account = try await provider.signInWithApple(idToken: idToken, nonce: nonce)
        try await finishSignIn(account, startedAt: gen)
    }

    func signInWithGoogle(redirectURL: URL,
                          authenticate: @MainActor (URL) async throws -> URL) async throws {
        let gen = generation
        let account = try await provider.signInWithOAuth(provider: "google", redirectURL: redirectURL,
                                                         authenticate: authenticate)
        try await finishSignIn(account, startedAt: gen)
    }

    /// Jeton pour les services liés au compte (synchronisation).
    func accessToken() async throws -> String { try await provider.accessToken() }

    func sendPasswordReset(email: String) async throws {
        try await provider.sendPasswordReset(email: email)
    }

    /// Rattache le journal de l'appareil au compte après confirmation explicite.
    func confirmLink() throws {
        guard case .pendingLink(let account) = state else { return }
        try linkStore.link(uid: account.uid)
        transition(to: .signedIn(account))
    }

    /// Refus du rattachement : on se déconnecte, le journal reste local et intact.
    func cancelLink() async {
        guard case .pendingLink = state else { return }
        try? await provider.signOut()
        transition(to: .signedOut)
    }

    /// Déconnexion : n'efface ni ne déverrouille jamais le journal.
    func signOut() async throws {
        try await provider.signOut()
        transition(to: .signedOut)
    }

    /// Suppression définitive du compte côté serveur. Le journal reste sur l'appareil
    /// mais n'est plus rattaché à aucun compte : un autre compte pourra s'y connecter.
    func deleteAccount() async throws {
        try await provider.deleteAccount()
        try? linkStore.unlink()
        transition(to: .signedOut)
    }

    /// Compte auquel le journal de cet appareil est rattaché, s'il y en a un.
    var linkedAccountUID: String? { linkStore.linkedUID() }

    /// À appeler uniquement après l'effacement confirmé du journal local
    /// (sauvegarde proposée avant), pour permettre de rattacher un autre compte.
    func unlinkJournalAfterLocalErase() throws {
        try linkStore.unlink()
    }

    // MARK: - Interne

    private func finishSignIn(_ account: AccountInfo, startedAt gen: Int) async throws {
        // La session a changé pendant l'attente réseau : on ignore ce résultat tardif.
        guard gen == generation else {
            try? await provider.signOut()
            throw AccountError.cancelled
        }
        if let linked = linkStore.linkedUID(), linked != account.uid {
            try? await provider.signOut()
            transition(to: .signedOut)
            throw AccountError.journalLinkedToAnotherAccount
        }
        apply(account, signOutOnConflict: true)
    }

    private func apply(_ account: AccountInfo?, signOutOnConflict: Bool) {
        guard let account else {
            transition(to: .signedOut)
            return
        }
        switch linkStore.linkedUID() {
        case nil:
            transition(to: .pendingLink(account))
        case account.uid?:
            transition(to: .signedIn(account))
        default:
            // Journal d'un autre compte : jamais de mélange.
            transition(to: .signedOut)
            if signOutOnConflict {
                let provider = provider
                Task { try? await provider.signOut() }
            }
        }
    }

    private func transition(to newState: SessionState) {
        guard newState != state else { return }
        state = newState
        generation += 1
    }
}

// MARK: - Création par défaut

extension SessionCoordinator {
    /// Coordinateur de l'app. Sans configuration Supabase valide, les comptes sont
    /// indisponibles (`isAvailable == false`) et Body X reste 100 % local.
    static func makeDefault() -> SessionCoordinator {
        let linkStore = KeychainAccountLinkStore()
        if let config = SupabaseConfig() {
            return SessionCoordinator(provider: SupabaseAuthProvider(config: config),
                                      linkStore: linkStore, isAvailable: true)
        }
        return SessionCoordinator(provider: UnavailableAuthProvider(),
                                  linkStore: linkStore, isAvailable: false)
    }
}

nonisolated struct UnavailableAuthProvider: AuthProvider {
    func restoredAccount() async -> AccountInfo? { nil }
    func signIn(email: String, password: String) async throws -> AccountInfo { throw AccountError.unknown }
    func createAccount(email: String, password: String) async throws -> AccountInfo { throw AccountError.unknown }
    func signInWithApple(idToken: String, nonce: String) async throws -> AccountInfo { throw AccountError.unknown }
    func signInWithOAuth(provider: String, redirectURL: URL,
                         authenticate: @MainActor (URL) async throws -> URL) async throws -> AccountInfo { throw AccountError.unknown }
    func accessToken() async throws -> String { throw AccountError.unknown }
    func deleteAccount() async throws { throw AccountError.unknown }
    func sendPasswordReset(email: String) async throws { throw AccountError.unknown }
    func signOut() async throws {}
    func accountChanges() -> AsyncStream<AccountInfo?> { AsyncStream { _ in } }
}
