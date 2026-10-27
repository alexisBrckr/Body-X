import Foundation

enum OnboardingDestination: Equatable {
    case evaluating
    case welcome
    case application
}

struct OnboardingPolicy {
    static let completionKey = "onboarding.completed.v1"

    private static let legacyKeys: Set<String> = [
        "bodyx_encounters",
        "profile.firstName",
        "profile.birthDate",
        "profile.gender",
        "profile.city",
        "profile.bio",
        "profile.imageBase64",
        "profile.customEmoji",
        "profile.customEmojiBgHex",
        "settings.theme",
        "settings.biometricLock",
        "settings.authenticationMethod",
        "settings.autolockSeconds",
        "settings.privacyMode",
        "settings.privacyShield",
        "settings.language",
        "sync.enabledUID"
    ]

    static func destination(
        completed: Bool,
        loadingState: DataLoadingState,
        hasAuthenticatedSession: Bool,
        defaults: UserDefaults = .standard
    ) -> OnboardingDestination {
        if completed || hasAuthenticatedSession {
            return .application
        }

        switch loadingState {
        case .loading:
            return .evaluating
        case .noExistingData:
            return hasLegacyInstallationEvidence(in: defaults) ? .application : .welcome
        case .loaded,
             .migrationRequired,
             .migrationSucceeded,
             .recoveryRequired,
             .decryptionError,
             .decodingError,
             .incompatibleFutureVersion:
            return .application
        }
    }

    static func hasLegacyInstallationEvidence(in defaults: UserDefaults) -> Bool {
        let storedKeys = Set(defaults.dictionaryRepresentation().keys)
        return !storedKeys.isDisjoint(with: legacyKeys)
    }
}
