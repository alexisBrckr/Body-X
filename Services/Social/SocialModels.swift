import Foundation

nonisolated struct SocialProfile: Equatable, Identifiable, Sendable {
    let userID: UUID
    let username: String
    let displayName: String
    /// Petite photo JPEG en base64 (nil si aucune, ou dans les résultats de recherche).
    var avatar: String? = nil
    var id: UUID { userID }
    var title: String { displayName.isEmpty ? "@" + username : displayName }
}

nonisolated enum FollowStatus: String, Sendable { case pending, accepted }

/// Une relation d'abonnement. `profile` est l'autre personne.
nonisolated struct FollowRelation: Equatable, Identifiable, Sendable {
    let profile: SocialProfile
    let status: FollowStatus
    var id: UUID { profile.userID }
}

/// Les statistiques qu'on peut partager. Ce sont toujours des nombres agrégés :
/// jamais de lieu, de prénom, de date ni de détail de rencontre.
nonisolated enum StatKey: String, CaseIterable, Codable, Sendable {
    case bodyCount = "body_count"
    case kissCount = "kiss_count"
    case preliCount = "preli_count"
    case totalCount = "total_count"
    case peopleCount = "people_count"
    case yearCount = "year_count"
    case monthCount = "month_count"
    case perMonth = "per_month"
    case bestMonthCount = "best_month_count"
    case avgRating = "avg_rating"
    case repeatPeople = "repeat_people"
    case meetAgainPct = "meet_again_pct"
    case longestGapDays = "longest_gap_days"
}

nonisolated struct SharedStats: Equatable, Sendable {
    var values: [StatKey: Double] = [:]
    /// Dernière publication par l'ami (nil pour mes propres chiffres).
    var updatedAt: Date?

    var isEmpty: Bool { values.isEmpty }
    subscript(key: StatKey) -> Double? { values[key] }

    var json: [String: Any] {
        Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, ($0.value * 10).rounded() / 10) })
    }

    init(values: [StatKey: Double] = [:]) { self.values = values }

    init(json: [String: Any]) {
        for key in StatKey.allCases {
            if let number = json[key.rawValue] as? NSNumber { values[key] = number.doubleValue }
        }
    }
}

/// Ce que l'utilisateur accepte de partager (tout est désactivé par défaut).
nonisolated struct SharingPreferences: Equatable, Codable, Sendable {
    var enabled: Set<StatKey> = []
    var isAnyOn: Bool { !enabled.isEmpty }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let enabled = try container.decodeIfPresent(Set<StatKey>.self, forKey: .enabled) {
            self.enabled = enabled
            return
        }
        // Ancien format (cinq interrupteurs) : on garde les choix déjà faits.
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        func on(_ key: LegacyKeys) -> Bool { (try? legacy.decodeIfPresent(Bool.self, forKey: key)) ?? false }
        if on(.body) { enabled.insert(.bodyCount) }
        if on(.kiss) { enabled.insert(.kissCount) }
        if on(.preli) { enabled.insert(.preliCount) }
        if on(.year) { enabled.insert(.yearCount) }
        if on(.rating) { enabled.insert(.avgRating) }
    }

    private enum CodingKeys: String, CodingKey { case enabled }
    private enum LegacyKeys: String, CodingKey { case body, kiss, preli, year, rating }
}

nonisolated enum SocialError: Error, Equatable {
    case usernameInvalid
    case usernameTaken
    case tooManyRequests
    case network
    case other
}

/// Motifs de signalement (valeurs acceptées par la table `reports`).
nonisolated enum ReportReason: String, CaseIterable, Sendable {
    case inappropriate, harassment, impersonation, other
}

nonisolated protocol SocialStore: Sendable {
    func myProfile(userID: UUID) async throws -> SocialProfile?
    func createProfile(userID: UUID, username: String, displayName: String) async throws
    func updateProfile(userID: UUID, displayName: String, avatar: String?) async throws
    func relations(userID: UUID) async throws -> (following: [FollowRelation], followers: [FollowRelation])
    func search(prefix: String) async throws -> [SocialProfile]
    func follow(me: UUID, target: UUID) async throws
    func accept(me: UUID, follower: UUID) async throws
    func removeRelation(me: UUID, other: UUID) async throws
    func stats(of userIDs: [UUID]) async throws -> [UUID: SharedStats]
    func publish(_ stats: SharedStats?, userID: UUID) async throws
    func block(target: UUID) async throws
    func unblock(me: UUID, target: UUID) async throws
    func blockedIDs(me: UUID) async throws -> [UUID]
    func report(me: UUID, target: UUID, reason: ReportReason) async throws
}
