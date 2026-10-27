import Foundation
import Observation

enum UsernameAvailability: Equatable {
    case unchecked
    case checking
    case available
    case unavailable
    case invalid(String)
    case failed
}

@MainActor
@Observable
final class SocialProfileViewModel {
    private let service: any SocialProfileService
    private(set) var profile: SocialProfile?
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var usernameAvailability: UsernameAvailability = .unchecked
    private(set) var errorMessage: String?
    private(set) var noticeMessage: String?
    private var currentUID: String?

    init(service: (any SocialProfileService)? = nil) {
        self.service = service ?? FirebaseSocialProfileService()
    }

    func accountChanged(to account: AuthenticatedAccount?) async {
        currentUID = account?.uid
        profile = nil
        usernameAvailability = .unchecked
        errorMessage = nil
        noticeMessage = nil

        guard let uid = account?.uid else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            profile = try await service.profile(uid: uid)
        } catch {
            errorMessage = L10n.text(
                "Impossible de charger le profil social.",
                "Unable to load the social profile."
            )
        }
    }

    func checkUsernameAvailability(_ username: String) async {
        guard let uid = currentUID else { return }
        usernameAvailability = .checking

        do {
            _ = try SocialProfileValidation.validateUsername(username)
            try await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            let available = try await service.isUsernameAvailable(username, for: uid)
            guard !Task.isCancelled else { return }
            usernameAvailability = available ? .available : .unavailable
        } catch is CancellationError {
            return
        } catch let validationError as UsernameValidationError {
            usernameAvailability = .invalid(Self.message(for: validationError))
        } catch SocialProfileServiceError.invalidUsername(let validationError) {
            usernameAvailability = .invalid(Self.message(for: validationError))
        } catch {
            usernameAvailability = .failed
        }
    }

    @discardableResult
    func save(
        displayName: String,
        username: String,
        avatarEmoji: String,
        avatarColorHex: String
    ) async -> Bool {
        guard let uid = currentUID, !isSaving else { return false }
        isSaving = true
        errorMessage = nil
        noticeMessage = nil
        defer { isSaving = false }

        do {
            profile = try await service.saveProfile(
                uid: uid,
                displayName: displayName,
                username: username,
                avatarEmoji: avatarEmoji,
                avatarColorHex: avatarColorHex
            )
            usernameAvailability = .available
            noticeMessage = L10n.text(
                "Profil social enregistré.",
                "Social profile saved."
            )
            return true
        } catch SocialProfileServiceError.invalidUsername(let error) {
            errorMessage = Self.message(for: error)
        } catch {
            errorMessage = L10n.text(
                "Ce pseudonyme est indisponible ou le profil n’a pas pu être enregistré.",
                "This username is unavailable or the profile could not be saved."
            )
        }
        return false
    }

    func clearMessages() {
        errorMessage = nil
        noticeMessage = nil
    }

    private static func message(for error: UsernameValidationError) -> String {
        switch error {
        case .tooShort:
            return L10n.text("Le pseudo doit contenir au moins 3 caractères.", "The username must contain at least 3 characters.")
        case .tooLong:
            return L10n.text("Le pseudo ne peut pas dépasser 20 caractères.", "The username cannot exceed 20 characters.")
        case .invalidCharacters:
            return L10n.text("Utilise uniquement lettres, chiffres, points et tirets bas.", "Use only letters, numbers, periods, and underscores.")
        case .reserved:
            return L10n.text("Ce pseudonyme est réservé ou invalide.", "This username is reserved or invalid.")
        }
    }
}
