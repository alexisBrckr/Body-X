import Foundation

nonisolated struct SocialProfile: Equatable, Identifiable, Sendable {
    let userID: UUID
    let username: String
    let displayName: String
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

/// Statistiques agrégées partagées. Jamais de détail de rencontre.
nonisolated struct SharedStats: Equatable, Sendable {
    var bodyCount: Int?
    var kissCount: Int?
    var preliCount: Int?
    var yearCount: Int?
    var avgRating: Double?

    var json: [String: Any] {
        var out: [String: Any] = [:]
        if let bodyCount { out["body_count"] = bodyCount }
        if let kissCount { out["kiss_count"] = kissCount }
        if let preliCount { out["preli_count"] = preliCount }
        if let yearCount { out["year_count"] = yearCount }
        if let avgRating { out["avg_rating"] = (avgRating * 10).rounded() / 10 }
        return out
    }

    init(bodyCount: Int? = nil, kissCount: Int? = nil, preliCount: Int? = nil,
         yearCount: Int? = nil, avgRating: Double? = nil) {
        self.bodyCount = bodyCount; self.kissCount = kissCount; self.preliCount = preliCount
        self.yearCount = yearCount; self.avgRating = avgRating
    }

    init(json: [String: Any]) {
        bodyCount = (json["body_count"] as? NSNumber)?.intValue
        kissCount = (json["kiss_count"] as? NSNumber)?.intValue
        preliCount = (json["preli_count"] as? NSNumber)?.intValue
        yearCount = (json["year_count"] as? NSNumber)?.intValue
        avgRating = (json["avg_rating"] as? NSNumber)?.doubleValue
    }
}

/// Ce que l'utilisateur accepte de partager (tout est désactivé par défaut).
nonisolated struct SharingPreferences: Equatable, Codable, Sendable {
    var body = false
    var kiss = false
    var preli = false
    var year = false
    var rating = false
    var isAnyOn: Bool { body || kiss || preli || year || rating }
}

nonisolated enum SocialError: Error, Equatable {
    case usernameInvalid
    case usernameTaken
    case network
    case other
}

nonisolated protocol SocialStore: Sendable {
    func myProfile(userID: UUID) async throws -> SocialProfile?
    func createProfile(userID: UUID, username: String, displayName: String) async throws
    func relations(userID: UUID) async throws -> (following: [FollowRelation], followers: [FollowRelation])
    func search(prefix: String) async throws -> [SocialProfile]
    func follow(me: UUID, target: UUID) async throws
    func accept(me: UUID, follower: UUID) async throws
    func removeRelation(me: UUID, other: UUID) async throws
    func stats(of userIDs: [UUID]) async throws -> [UUID: SharedStats]
    func publish(_ stats: SharedStats?, userID: UUID) async throws
}
