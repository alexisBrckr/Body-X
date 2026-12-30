import Foundation
import Combine
import CryptoKit

/// Pilote la synchronisation chiffrée : activation, code de récupération, nouveaux appareils
/// et tours de synchro automatiques. Aucune vue ne parle au serveur directement.
@MainActor
final class SyncCoordinator: ObservableObject {
    enum Status: Equatable {
        case unavailable          // pas de compte connecté
        case checking
        case needsSetup           // compte connecté, synchro jamais activée
        case needsRecoveryCode    // synchro activée ailleurs : il faut le code sur cet appareil
        case ready
        case syncing
        case deletionBlocked(count: Int, fromServer: Bool)   // suppression en masse : attend ton choix
    }

    enum Failure: Equatable { case network, invalidCode, keyExists, other }

    @Published private(set) var status: Status = .unavailable
    @Published private(set) var lastSync: Date?
    @Published private(set) var failure: Failure?
    /// Code à montrer une seule fois, juste après l'activation.
    @Published var recoveryCodeToShow: String?

    private let session: SessionCoordinator
    private let journal: EncounterViewModel
    private let keyStore: JournalKeyStore
    private let stateStore: SyncStateStore
    private let makeRemote: (AccountInfo, SessionCoordinator) -> RemoteSyncStore?
    private var cancellables = Set<AnyCancellable>()
    private var debounce: Task<Void, Never>?
    private var account: AccountInfo?
    private var running = false

    init(session: SessionCoordinator, journal: EncounterViewModel,
         keyStore: JournalKeyStore = KeychainJournalKeyStore(),
         stateStore: SyncStateStore = FileSyncStateStore(),
         makeRemote: @escaping (AccountInfo, SessionCoordinator) -> RemoteSyncStore?) {
        self.session = session
        self.journal = journal
        self.keyStore = keyStore
        self.stateStore = stateStore
        self.makeRemote = makeRemote

        session.$state
            .sink { [weak self] state in self?.sessionChanged(state) }
            .store(in: &cancellables)
        journal.$encounters.dropFirst().map { _ in () }
            .merge(with: journal.$persons.dropFirst().map { _ in () })
            .sink { [weak self] in self?.scheduleSync() }
            .store(in: &cancellables)
    }

    // MARK: Session

    private func sessionChanged(_ state: SessionState) {
        guard case .signedIn(let account) = state else {
            // La clé reste dans le Keychain de l'appareil : se reconnecter reprend la synchro.
            account = nil
            status = .unavailable
            recoveryCodeToShow = nil
            return
        }
        guard self.account?.uid != account.uid else { return }
        self.account = account
        Task { await evaluate() }
    }

    private func evaluate() async {
        guard let account, let remote = makeRemote(account, session) else { status = .unavailable; return }
        if let key = keyStore.key(for: account.uid) {
            try? keyStore.save(key, for: account.uid)   // migre une ancienne clé locale vers le Trousseau iCloud
            status = .ready; await syncNow(); return
        }
        status = .checking
        do {
            status = try await remote.fetchKeyBundle() == nil ? .needsSetup : .needsRecoveryCode
        } catch {
            failure = .network
            status = .needsSetup
        }
    }

    // MARK: Actions

    /// Oublie seulement l'état de synchro d'un compte (sa clé et ses données serveur restent intactes).
    /// À utiliser quand le journal local de ce compte est retiré de l'appareil : s'il revient, il repart
    /// d'un état vierge au lieu de prendre le journal vide pour des suppressions à envoyer au serveur.
    func resetSyncState(uid: String) {
        stateStore.remove(uid: uid)
    }

    /// Oublie la clé et l'état de synchro de cet appareil (après suppression du compte).
    func forget(uid: String) {
        keyStore.remove(for: uid)
        stateStore.remove(uid: uid)
    }

    /// Première activation : crée la clé, l'enveloppe avec un nouveau code de récupération.
    func enable() async {
        guard let account, let remote = makeRemote(account, session) else { return }
        failure = nil
        do {
            let key = JournalCrypto.generateJournalKey()
            let code = try JournalCrypto.generateRecoveryCode()
            let wrapped = try JournalCrypto.wrap(key, recoveryCode: code, userID: account.uid)
            try await remote.createKeyBundle(RemoteKeyBundle(wrappedKey: wrapped.wrappedKey, salt: wrapped.salt))
            try keyStore.save(key, for: account.uid)
            recoveryCodeToShow = code
            status = .ready
            await syncNow()
        } catch SyncError.keyBundleAlreadyExists {
            failure = .keyExists
            status = .needsRecoveryCode
        } catch {
            failure = .network
        }
    }

    /// Nouvel appareil : le code de récupération déverrouille la clé du journal.
    func restore(code: String) async {
        guard let account, let remote = makeRemote(account, session) else { return }
        failure = nil
        do {
            guard let bundle = try await remote.fetchKeyBundle() else { status = .needsSetup; return }
            let key = try JournalCrypto.unwrap(.init(wrappedKey: bundle.wrappedKey, salt: bundle.salt),
                                               recoveryCode: code, userID: account.uid)
            try keyStore.save(key, for: account.uid)
            status = .ready
            await syncNow()
        } catch is JournalCrypto.CryptoError {
            failure = .invalidCode
        } catch {
            failure = .network
        }
    }

    func scheduleSync() {
        guard case .ready = status else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Résolution d'une suppression en masse bloquée.
    enum Resolution {
        case allow          // je veux vraiment supprimer
        case keepMine       // garde mes données de cet appareil (elles reviennent sur le serveur)
        case restoreServer  // reprends tout depuis le serveur
    }

    func resolveBlockedDeletion(_ resolution: Resolution) async {
        guard case .deletionBlocked = status, let account else { return }
        status = .ready
        switch resolution {
        case .allow:
            await syncNow(allowMassDeletion: true)
        case .keepMine, .restoreServer:
            stateStore.remove(uid: account.uid)   // repart d'un état vierge : rien n'est supprimé
            await syncNow()
        }
    }

    func syncNow(allowMassDeletion: Bool = false) async {
        guard !running, status == .ready, let account,
              let key = keyStore.key(for: account.uid),
              let remote = makeRemote(account, session),
              let snapshot = journal.syncSnapshot() else { return }
        running = true
        status = .syncing
        defer { running = false; if case .syncing = status { status = .ready } }
        do {
            let engine = SyncEngine(remote: remote)
            let outcome = try await engine.run(snapshot: snapshot, key: key, state: stateStore.load(uid: account.uid),
                                               allowMassDeletion: allowMassDeletion)
            journal.applySyncChanges(outcome.changes)
            var state = outcome.state
            if !outcome.changes.isEmpty, let after = journal.syncSnapshot() {
                state = SyncEngine.reconcile(state, applied: outcome.changes, snapshot: after)
            }
            try stateStore.save(state, uid: account.uid)
            lastSync = Date()
            failure = nil
        } catch SyncError.network {
            failure = .network
        } catch SyncError.massDeletion(let count, let fromServer) {
            status = .deletionBlocked(count: count, fromServer: fromServer)
        } catch {
            failure = .other
        }
    }
}

extension SyncCoordinator {
    /// Branche la synchro sur Supabase quand la configuration existe.
    static func makeDefault(session: SessionCoordinator, journal: EncounterViewModel) -> SyncCoordinator {
        SyncCoordinator(session: session, journal: journal) { account, session in
            guard let config = SupabaseConfig() else { return nil }
            return SupabaseSyncStore(config: config, userID: account.uid,
                                     accessToken: { try await session.accessToken() })
        }
    }
}
