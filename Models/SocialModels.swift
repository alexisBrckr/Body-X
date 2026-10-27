import Foundation

struct SocialProfile: Identifiable, Equatable, Sendable {
    var id: String { uid }

    let uid: String
    let displayName: String
    let username: String
    let normalizedUsername: String
    let avatarEmoji: String
    let avatarColorHex: String
    let createdAt: Date
    let updatedAt: Date

    var isComplete: Bool {
        !normalizedUsername.isEmpty
    }
}

struct SocialProfileSearchPage: Equatable, Sendable {
    let profiles: [SocialProfile]
    let nextCursor: String?
}

@MainActor
protocol SocialObservation: AnyObject {
    func cancel()
}

enum UsernameValidationError: Error, Equatable {
    case tooShort
    case tooLong
    case invalidCharacters
    case reserved
}

enum SocialProfileValidation {
    static let minimumUsernameLength = 3
    static let maximumUsernameLength = 20
    static let reservedUsernames: Set<String> = [
        "admin", "administrator", "bodyx", "body.x", "moderator", "support",
        "security", "help", "firebase", "google", "apple"
    ]

    static func normalizeUsername(_ value: String) -> String {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasPrefix("@") {
            normalized.removeFirst()
        }
        return normalized.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func validateUsername(_ value: String) throws -> String {
        let normalized = normalizeUsername(value)
        guard normalized.count >= minimumUsernameLength else {
            throw UsernameValidationError.tooShort
        }
        guard normalized.count <= maximumUsernameLength else {
            throw UsernameValidationError.tooLong
        }
        guard normalized.range(of: "^[a-z0-9._]+$", options: .regularExpression) != nil else {
            throw UsernameValidationError.invalidCharacters
        }
        guard !normalized.hasPrefix("."),
              !normalized.hasSuffix("."),
              !normalized.contains(".."),
              !reservedUsernames.contains(normalized) else {
            throw UsernameValidationError.reserved
        }
        return normalized
    }
}

enum FollowRequestState: String, Sendable {
    case pending
}

struct FollowRequest: Identifiable, Equatable, Sendable {
    let id: String
    let requesterUID: String
    let targetUID: String
    let createdAt: Date
    let state: FollowRequestState
}

struct FollowRelationship: Identifiable, Equatable, Sendable {
    let id: String
    let followerUID: String
    let followingUID: String
    let createdAt: Date
}

enum FollowState: Equatable, Sendable {
    case none
    case requestSent
    case requestReceived
    case following
    case blockedByMe
    case blockedByOtherUser
}

enum SharedStatisticKind: String, CaseIterable, Identifiable, Sendable {
    case bodyCount
    case preliCount
    case kissCount
    case uniquePeopleCount
    case currentYearCount
    case averageRating
    case monthlyTrend
    case activityHeatmap
    case contextBreakdown
    case topCity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bodyCount: return L10n.text("Bodycount total", "Total body count")
        case .preliCount: return L10n.text("Prelicount total", "Total preli count")
        case .kissCount: return L10n.text("Kisscount total", "Total kiss count")
        case .uniquePeopleCount: return L10n.text("Personnes uniques", "Unique people")
        case .currentYearCount: return L10n.text("Année en cours", "Current year")
        case .averageRating: return L10n.text("Note moyenne", "Average rating")
        case .monthlyTrend: return L10n.text("Évolution mensuelle", "Monthly trend")
        case .activityHeatmap: return L10n.text("Heatmap d’activité", "Activity heatmap")
        case .contextBreakdown: return L10n.text("Répartition par contexte", "Context breakdown")
        case .topCity: return L10n.text("Ville la plus fréquente", "Most frequent city")
        }
    }

    var isEspeciallySensitive: Bool {
        self == .activityHeatmap || self == .topCity
    }
}

struct StatisticsPrivacySettings: Equatable, Sendable {
    private(set) var enabledKinds: Set<SharedStatisticKind>

    init(enabledKinds: Set<SharedStatisticKind> = []) {
        self.enabledKinds = enabledKinds
    }

    var hasEnabledStatistics: Bool {
        !enabledKinds.isEmpty
    }

    func isEnabled(_ kind: SharedStatisticKind) -> Bool {
        enabledKinds.contains(kind)
    }

    mutating func set(_ kind: SharedStatisticKind, enabled: Bool) {
        if enabled {
            enabledKinds.insert(kind)
        } else {
            enabledKinds.remove(kind)
        }
    }
}

struct SharedStatistics: Equatable, Sendable {
    let ownerUID: String
    let updatedAt: Date
    let bodyCount: Int?
    let preliCount: Int?
    let kissCount: Int?
    let uniquePeopleCount: Int?
    let currentYearCount: Int?
    let averageRating: Double?
    let monthlyTrend: [String: Int]?
    let activityHeatmap: [String: Int]?
    let contextBreakdown: [String: Int]?
    let topCity: String?
}

struct SocialCounts: Equatable, Sendable {
    let followerCount: Int
    let followingCount: Int
    let updatedAt: Date
}
