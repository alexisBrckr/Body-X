import Foundation
import Combine

/// Abonnés / abonnements et partage de statistiques agrégées. Le journal n'est jamais envoyé ici.
@MainActor
final class SocialCoordinator: ObservableObject {
    @Published private(set) var profile: SocialProfile?
    @Published private(set) var isLoaded = false
    @Published private(set) var following: [FollowRelation] = []
    @Published private(set) var followers: [FollowRelation] = []
    @Published private(set) var results: [SocialProfile] = []
    @Published private(set) var friendStats: [UUID: SharedStats] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?
    @Published var sharing: SharingPreferences {
        didSet { saveSharing(); Task { await publishStats() } }
    }

    private let session: SessionCoordinator
    private let journal: EncounterViewModel
    private let makeStore: (SessionCoordinator) -> SocialStore?
    private let defaults: UserDefaults
    private var store: SocialStore?
    private var me: UUID?
    private var cancellables = Set<AnyCancellable>()

    init(session: SessionCoordinator, journal: EncounterViewModel, defaults: UserDefaults = .standard,
         makeStore: @escaping (SessionCoordinator) -> SocialStore?) {
        self.session = session
        self.journal = journal
        self.defaults = defaults
        self.makeStore = makeStore
        if let data = defaults.data(forKey: "social.sharing"),
           let saved = try? JSONDecoder().decode(SharingPreferences.self, from: data) { sharing = saved }
        else { sharing = SharingPreferences() }

        session.$state.sink { [weak self] state in self?.sessionChanged(state) }.store(in: &cancellables)
        journal.$encounters.dropFirst().debounce(for: .seconds(5), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.publishStats() } }.store(in: &cancellables)
    }

    private func saveSharing() {
        if let data = try? JSONEncoder().encode(sharing) { defaults.set(data, forKey: "social.sharing") }
    }

    private func sessionChanged(_ state: SessionState) {
        guard case .signedIn(let account) = state, let id = UUID(uuidString: account.uid) else {
            me = nil; store = nil; profile = nil; isLoaded = false
            following = []; followers = []; results = []; friendStats = [:]
            return
        }
        guard me != id else { return }
        me = id
        store = makeStore(session)
        Task { await refresh() }
    }

    // MARK: Actions

    func refresh() async {
        guard let store, let me else { return }
        await run {
            self.profile = try await store.myProfile(userID: me)
            if self.profile != nil {
                let rel = try await store.relations(userID: me)
                self.following = rel.following
                self.followers = rel.followers
                let accepted = rel.following.filter { $0.status == .accepted }.map(\.profile.userID)
                self.friendStats = try await store.stats(of: accepted)
            }
            self.isLoaded = true
        }
        await publishStats()
    }

    func createProfile(username: String, displayName: String) async {
        guard let store, let me else { return }
        let name = Self.normalizedUsername(username)
        guard Self.isValidUsername(name) else {
            errorMessage = L10n.text("Pseudo invalide : 3 à 20 caractères, minuscules, chiffres ou _.",
                                     "Invalid username: 3–20 characters, lowercase letters, digits or _.")
            return
        }
        await run {
            try await store.createProfile(userID: me, username: name,
                                          displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        await refresh()
    }

    static func normalizedUsername(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "@", with: "")
    }

    static func isValidUsername(_ name: String) -> Bool {
        (3...20).contains(name.count) && name.allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "_" }
    }

    func search(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
        guard let store, query.count >= 3 else { results = []; return }
        do { results = try await store.search(prefix: query) } catch { results = [] }
    }

    func follow(_ target: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.follow(me: me, target: target.userID) }
        results.removeAll { $0.userID == target.userID }
        await refresh()
    }

    func accept(_ follower: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.accept(me: me, follower: follower.userID) }
        await refresh()
    }

    /// Se désabonner, refuser une demande ou retirer un abonné.
    func remove(_ other: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.removeRelation(me: me, other: other.userID) }
        await refresh()
    }

    /// Publie les statistiques choisies (rien du tout si tout est désactivé : la ligne est supprimée).
    func publishStats() async {
        guard let store, let me, profile != nil else { return }
        guard journal.syncSnapshot() != nil else { return }
        let stats: SharedStats? = sharing.isAnyOn ? SharedStats(
            bodyCount: sharing.body ? journal.count(for: .body) : nil,
            kissCount: sharing.kiss ? journal.count(for: .kiss) : nil,
            preliCount: sharing.preli ? journal.count(for: .preli) : nil,
            yearCount: sharing.year ? journal.thisYearCount(for: .body) : nil,
            avgRating: sharing.rating ? journal.averageRating(for: .body) : nil) : nil
        try? await store.publish(stats, userID: me)
    }

    private func run(_ operation: @escaping () async throws -> Void) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do { try await operation() }
        catch SocialError.usernameTaken {
            errorMessage = L10n.text("Ce pseudo est déjà pris.", "That username is taken.")
        } catch SocialError.usernameInvalid {
            errorMessage = L10n.text("Pseudo invalide : 3 à 20 caractères, lettres, chiffres ou _.",
                                     "Invalid username: 3–20 characters, letters, digits or _.")
        } catch SyncError.conflict {
            // Demande déjà envoyée : rien à signaler.
        } catch {
            errorMessage = L10n.text("Connexion impossible. Réessaie plus tard.", "Could not connect. Try again later.")
        }
    }
}

extension SocialCoordinator {
    static func makeDefault(session: SessionCoordinator, journal: EncounterViewModel) -> SocialCoordinator {
        SocialCoordinator(session: session, journal: journal) { session in
            guard let config = SupabaseConfig() else { return nil }
            return SupabaseSocialStore(rest: SupabaseREST(config: config, accessToken: { try await session.accessToken() }))
        }
    }
}
