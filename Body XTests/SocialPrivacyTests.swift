import Foundation
import Testing
@testable import Body_X

@Suite("Social privacy and onboarding", .serialized)
struct SocialPrivacyTests {
    @Test("A fresh empty installation sees onboarding")
    func freshInstallation() {
        let defaults = isolatedDefaults()
        let destination = OnboardingPolicy.destination(
            completed: false,
            loadingState: .noExistingData,
            hasAuthenticatedSession: false,
            defaults: defaults
        )
        #expect(destination == .welcome)
    }

    @Test("An encrypted or migrated journal never sees onboarding")
    func existingJournalSkipsOnboarding() {
        let defaults = isolatedDefaults()

        #expect(OnboardingPolicy.destination(
            completed: false,
            loadingState: .loaded,
            hasAuthenticatedSession: false,
            defaults: defaults
        ) == .application)

        #expect(OnboardingPolicy.destination(
            completed: false,
            loadingState: .migrationSucceeded(fromVersion: 1),
            hasAuthenticatedSession: false,
            defaults: defaults
        ) == .application)

        #expect(OnboardingPolicy.destination(
            completed: false,
            loadingState: .decodingError,
            hasAuthenticatedSession: false,
            defaults: defaults
        ) == .application)
    }

    @Test("Legacy preferences and Firebase sessions skip onboarding")
    func legacyEvidenceSkipsOnboarding() {
        let defaults = isolatedDefaults()
        defaults.set(true, forKey: "settings.privacyMode")

        #expect(OnboardingPolicy.destination(
            completed: false,
            loadingState: .noExistingData,
            hasAuthenticatedSession: false,
            defaults: defaults
        ) == .application)

        defaults.removeObject(forKey: "settings.privacyMode")
        #expect(OnboardingPolicy.destination(
            completed: false,
            loadingState: .noExistingData,
            hasAuthenticatedSession: true,
            defaults: defaults
        ) == .application)
    }

    @Test("Usernames are normalized and validated")
    func usernameValidation() throws {
        #expect(try SocialProfileValidation.validateUsername("@Alexis.B") == "alexis.b")
        #expect(throws: UsernameValidationError.self) {
            try SocialProfileValidation.validateUsername("ab")
        }
        #expect(throws: UsernameValidationError.self) {
            try SocialProfileValidation.validateUsername("admin")
        }
        #expect(throws: UsernameValidationError.self) {
            try SocialProfileValidation.validateUsername("alexis b")
        }
    }

    @Test("All statistics are private by default")
    func statisticsPrivateByDefault() {
        let settings = StatisticsPrivacySettings()
        #expect(!settings.hasEnabledStatistics)
        for kind in SharedStatisticKind.allCases {
            #expect(!settings.isEnabled(kind))
        }
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "SocialPrivacyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
