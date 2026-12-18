import Foundation
import Combine
import UserNotifications

/// Abonnés / abonnements et partage de statistiques agrégées. Le journal n'est jamais envoyé ici.
@MainActor
final class SocialCoordinator: ObservableObject {
    @Published private(set) var profile: SocialProfile?
    @Published private(set) var isLoaded = false
    @Published private(set) var following: [FollowRelation] = []
    @Published private(set) var followers: [FollowRelation] = []
    @Published private(set) var results: [SocialProfile] = []
    @Published private(set) var friendStats: [UUID: SharedStats] = [:]
    @Published private(set) var blocked: [SocialProfile] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isSearching = false
    private var searchTask: Task<Void, Never>?
    @Published private(set) var errorMessage: String?
    @Published private(set) var searchFailed = false
    @Published private(set) var loadFailed = false
    func dismissError() { errorMessage = nil }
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
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.reconcileAvatar() } }.store(in: &cancellables)
        journal.$encounters.dropFirst().debounce(for: .seconds(5), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { await self?.publishStats() } }.store(in: &cancellables)
    }

    private func saveSharing() {
        if let data = try? JSONEncoder().encode(sharing) { defaults.set(data, forKey: "social.sharing") }
    }

    private func sessionChanged(_ state: SessionState) {
        guard case .signedIn(let account) = state, let id = UUID(uuidString: account.uid) else {
            me = nil; store = nil; profile = nil; isLoaded = false
            following = []; followers = []; blocked = []; results = []; friendStats = [:]
            loadFailed = false; errorMessage = nil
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
        loadFailed = false
        await run {
            self.profile = try await store.myProfile(userID: me)
            if self.profile != nil {
                let rel = try await store.relations(userID: me)
                self.following = rel.following
                self.followers = rel.followers
                self.notifyAboutChanges(rel.followers, rel.following)
                // Tolérant : si la liste des blocages est indisponible, le reste de l'écran continue de fonctionner.
                if let ids = try? await store.blockedIDs(me: me) { self.blocked = self.blockedProfiles(ids) }
                let accepted = rel.following.filter { $0.status == .accepted }.map(\.profile.userID)
                self.friendStats = try await store.stats(of: accepted)
            }
            self.isLoaded = true
        }
        if !isLoaded { loadFailed = true }
        await reconcileAvatar()
        await publishStats()
    }

    // MARK: Notifications (locales)

    /// Demande l'autorisation une seule fois ; refusée, les demandes restent visibles dans l'onglet Amis (pastille + « Demandes »).
    func requestNotificationAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        center.delegate = ForegroundNotificationDelegate.shared
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
    }

    /// Alerte sur une nouvelle demande reçue ou une demande acceptée. Texte neutre : jamais de pseudo sur l'écran verrouillé.
    private func notifyAboutChanges(_ followers: [FollowRelation], _ following: [FollowRelation]) {
        let pendingIDs = Set(followers.filter { $0.status == .pending }.map { $0.profile.userID.uuidString })
        let acceptedIDs = Set(following.filter { $0.status == .accepted }.map { $0.profile.userID.uuidString })
        let knownPending = defaults.stringArray(forKey: "social.knownPending")
        let knownAccepted = defaults.stringArray(forKey: "social.knownAccepted")
        defaults.set(Array(pendingIDs), forKey: "social.knownPending")
        defaults.set(Array(acceptedIDs), forKey: "social.knownAccepted")

        UNUserNotificationCenter.current().setBadgeCount(pendingIDs.count)

        // Premier passage : on enregistre l'état actuel sans notifier l'existant.
        if let knownPending, !pendingIDs.subtracting(knownPending).isEmpty {
            post(id: "follow-request", title: "Body X",
                 body: L10n.text("Nouvelle demande d'abonnement", "New follow request"))
        }
        if let knownAccepted, !acceptedIDs.subtracting(knownAccepted).isEmpty {
            post(id: "follow-accepted", title: "Body X",
                 body: L10n.text("Ta demande a été acceptée", "Your request was accepted"))
        }
    }

    private func post(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: "\(id)-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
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
                                          displayName: String(displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)))
        }
        await refresh()
    }

    static func normalizedUsername(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "@", with: "")
    }

    static func isValidUsername(_ name: String) -> Bool {
        (3...20).contains(name.count) && name.allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "_" }
    }

    /// Recherche avec une courte attente : une frappe qui suit annule la précédente.
    func search(_ text: String) async {
        searchTask?.cancel()
        let query = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
        guard let store, query.count >= 3 else { results = []; isSearching = false; searchFailed = false; return }
        isSearching = true
        searchFailed = false
        let task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            var found: [SocialProfile] = []
            var failed = false
            do { found = try await store.search(prefix: query) } catch { failed = true }
            guard !Task.isCancelled else { return }
            results = found
            searchFailed = failed
            isSearching = false
        }
        searchTask = task
        await task.value
    }

    /// Demandes d'abonnement en attente de ta réponse (pastille de l'onglet Amis).
    var pendingRequestCount: Int { followers.filter { $0.status == .pending }.count }

    func followStatus(of userID: UUID) -> FollowStatus? { following.first { $0.profile.userID == userID }?.status }
    func followsMe(_ userID: UUID) -> Bool { followers.contains { $0.profile.userID == userID && $0.status == .accepted } }

    func follow(_ target: SocialProfile) async {
        guard let store, let me else { return }
        guard followStatus(of: target.userID) == nil, target.userID != me else { return }
        await run { try await store.follow(me: me, target: target.userID) }
        await refresh()
    }

    func accept(_ follower: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.accept(me: me, follower: follower.userID) }
        await refresh()
    }

    // MARK: Bloquer et signaler

    private let blockedNamesKey = "social.blockedNames"

    /// Le serveur ne rend plus le profil d'une personne bloquée : on garde son nom localement pour la liste « Comptes bloqués ».
    private func rememberBlocked(_ profile: SocialProfile) {
        var names = defaults.dictionary(forKey: blockedNamesKey) as? [String: [String]] ?? [:]
        names[profile.userID.uuidString] = [profile.username, profile.displayName]
        defaults.set(names, forKey: blockedNamesKey)
    }

    private func blockedProfiles(_ ids: [UUID]) -> [SocialProfile] {
        let names = defaults.dictionary(forKey: blockedNamesKey) as? [String: [String]] ?? [:]
        return ids.map { id in
            if let value = names[id.uuidString], value.count == 2 {
                return SocialProfile(userID: id, username: value[0], displayName: value[1])
            }
            return SocialProfile(userID: id, username: "", displayName: L10n.text("Compte bloqué", "Blocked account"))
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// Bloque : coupe toute relation dans les deux sens ; la personne n'est pas prévenue.
    func block(_ target: SocialProfile) async {
        guard let store, let me, target.userID != me else { return }
        if await run({ try await store.block(target: target.userID) }) {
            rememberBlocked(target)
            results.removeAll { $0.userID == target.userID }
        }
        await refresh()
    }

    func unblock(_ target: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.unblock(me: me, target: target.userID) }
        await refresh()
    }

    /// Envoie un signalement ; renvoie `true` s'il a bien été enregistré.
    func report(_ target: SocialProfile, reason: ReportReason) async -> Bool {
        guard let store, let me, target.userID != me else { return false }
        return await run { try await store.report(me: me, target: target.userID, reason: reason) }
    }

    /// Se désabonner, refuser une demande ou retirer un abonné.
    func remove(_ other: SocialProfile) async {
        guard let store, let me else { return }
        await run { try await store.removeRelation(me: me, other: other.userID) }
        await refresh()
    }

    /// Modifie le nom affiché (la photo est gérée par `reconcileAvatar`).
    func updateDisplayName(_ displayName: String) async {
        guard let store, let me, let current = profile else { return }
        let name = String(displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        await run { try await store.updateProfile(userID: me, displayName: name, avatar: current.avatar) }
        await refresh()
    }

    // MARK: Photo de profil (partagée avec l'écran Profil)

    /// Garde la photo de profil locale et celle du serveur identiques, dans les deux sens :
    /// - changée ici (Profil ou Amis) : elle est publiée ;
    /// - changée depuis un autre appareil : elle est reprise ici ;
    /// - première fois : on publie ma photo locale, ou on reprend celle du serveur si je n'en ai pas.
    func reconcileAvatar() async {
        guard let store, let me, let current = profile else { return }
        let local = AvatarCodec.localAvatar(defaults)
        let server = current.avatar ?? ""
        let last = defaults.string(forKey: "social.lastAvatar")
        if local == server { defaults.set(local, forKey: "social.lastAvatar"); return }

        let localChanged = last != nil ? local != last : !local.isEmpty
        if localChanged {
            do {
                try await store.updateProfile(userID: me, displayName: current.displayName, avatar: local.isEmpty ? nil : local)
                defaults.set(local, forKey: "social.lastAvatar")
                profile = SocialProfile(userID: current.userID, username: current.username,
                                        displayName: current.displayName, avatar: local.isEmpty ? nil : local)
            } catch { /* nouvel essai à la prochaine synchro */ }
        } else {
            AvatarCodec.apply(server, to: defaults)
            defaults.set(server, forKey: "social.lastAvatar")
        }
    }

    func setSharing(_ key: StatKey, _ on: Bool) {
        if on { sharing.enabled.insert(key) } else { sharing.enabled.remove(key) }
    }

    func setAllSharing(_ on: Bool) {
        sharing.enabled = on ? Set(StatKey.allCases) : []
    }

    /// Valeur actuelle de chaque statistique, calculée sur le journal local.
    func currentValues() -> [StatKey: Double] {
        let all = journal.encounters
        let insights = StatsInsights(encounters: all)
        var out: [StatKey: Double] = [
            .bodyCount: Double(journal.count(for: .body)),
            .kissCount: Double(journal.count(for: .kiss)),
            .preliCount: Double(journal.count(for: .preli)),
            .totalCount: Double(all.count),
            .peopleCount: Double(journal.uniquePeopleCount),
            .yearCount: Double(journal.thisYearCount(for: .body)),
            .monthCount: Double(insights.thisMonthCount),
            .repeatPeople: Double(insights.repeatPeople)
        ]
        let rating = journal.averageRating(for: .body)
        if rating > 0 { out[.avgRating] = rating }
        if let perMonth = insights.perMonth { out[.perMonth] = perMonth }
        if let best = insights.bestMonth { out[.bestMonthCount] = Double(best.count) }
        if let pct = insights.meetAgainPercent { out[.meetAgainPct] = Double(pct) }
        if let gap = insights.longestGapDays { out[.longestGapDays] = Double(gap) }
        return out
    }

    /// Publie les statistiques choisies (rien du tout si tout est désactivé : la ligne est supprimée).
    func publishStats() async {
        guard let store, let me, profile != nil else { return }
        guard journal.syncSnapshot() != nil else { return }
        let stats: SharedStats? = sharing.isAnyOn
            ? SharedStats(values: currentValues().filter { sharing.enabled.contains($0.key) })
            : nil
        try? await store.publish(stats, userID: me)
    }

    @discardableResult
    private func run(_ operation: @escaping () async throws -> Void) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do { try await operation(); return true }
        catch SocialError.usernameTaken {
            errorMessage = L10n.text("Ce pseudo est déjà pris.", "That username is taken.")
        } catch SocialError.usernameInvalid {
            errorMessage = L10n.text("Pseudo invalide : 3 à 20 caractères, lettres, chiffres ou _.",
                                     "Invalid username: 3–20 characters, letters, digits or _.")
        } catch SocialError.tooManyRequests {
            errorMessage = L10n.text("Trop de demandes envoyées. Réessaie plus tard.", "Too many requests. Try again later.")
        } catch SyncError.conflict {
            // Demande déjà envoyée : rien à signaler.
        } catch SyncError.unauthorized {
            errorMessage = L10n.text("Action refusée. Reconnecte-toi si le problème continue.",
                                     "Action refused. Sign in again if the problem continues.")
        } catch {
            errorMessage = L10n.text("Connexion impossible. Réessaie plus tard.", "Could not connect. Try again later.")
        }
        return false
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


/// Affiche les alertes même quand l'app est ouverte.
final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = ForegroundNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound, .badge] }
}
