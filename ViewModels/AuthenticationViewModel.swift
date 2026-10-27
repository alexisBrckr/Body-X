import Foundation
import Observation

@MainActor
@Observable
final class AuthenticationViewModel {
    private let authenticationService: any AuthenticationService
    private let profileService: any UserProfileService
    private var hasStarted = false

    private(set) var sessionState: AccountSessionState = .loading
    private(set) var profile: AccountProfile?
    private(set) var isWorking = false
    private(set) var errorMessage: String?
    private(set) var noticeMessage: String?

    init(
        authenticationService: (any AuthenticationService)? = nil,
        profileService: (any UserProfileService)? = nil
    ) {
        self.authenticationService = authenticationService ?? FirebaseAuthenticationService()
        self.profileService = profileService ?? FirebaseUserProfileService()
    }

    var account: AuthenticatedAccount? {
        guard case .signedIn(let account) = sessionState else {
            return nil
        }
        return account
    }

    var isSignedIn: Bool {
        account != nil
    }

    var isGoogleSignInAvailable: Bool {
#if canImport(GoogleSignIn)
        true
#else
        false
#endif
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        authenticationService.startObserving { [weak self] account in
            guard let self else { return }

            if let account {
                sessionState = .signedIn(account)
                Task {
                    await self.loadProfile(for: account)
                }
            } else {
                sessionState = .signedOut
                profile = nil
            }
        }
    }

    func signIn(email: String, password: String) async -> Bool {
        await performAuthentication {
            try await authenticationService.signIn(
                email: Self.normalizedEmail(email),
                password: password
            )
        }
    }

    func createAccount(email: String, password: String) async -> Bool {
        await performAuthentication {
            try await authenticationService.createAccount(
                email: Self.normalizedEmail(email),
                password: password
            )
        }
    }

    func signInWithGoogle() async -> Bool {
        await performAuthentication {
            try await authenticationService.signInWithGoogle()
        }
    }

    func sendPasswordReset(email: String) async -> Bool {
        clearMessages()
        let normalizedEmail = Self.normalizedEmail(email)
        guard !normalizedEmail.isEmpty else {
            errorMessage = L10n.text(
                "Saisis ton adresse e-mail.",
                "Enter your email address."
            )
            return false
        }

        isWorking = true
        defer { isWorking = false }

        do {
            try await authenticationService.sendPasswordReset(email: normalizedEmail)
            noticeMessage = L10n.text(
                "Si un compte correspond à cette adresse, un e-mail de réinitialisation a été envoyé.",
                "If an account matches this address, a password reset email has been sent."
            )
            return true
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    func resendEmailVerification() async {
        clearMessages()
        isWorking = true
        defer { isWorking = false }

        do {
            try await authenticationService.sendEmailVerification()
            noticeMessage = L10n.text(
                "E-mail de vérification envoyé.",
                "Verification email sent."
            )
        } catch {
            errorMessage = message(for: error)
        }
    }

    func signOut() {
        clearMessages()

        do {
            try authenticationService.signOut()
            profile = nil
            sessionState = .signedOut
            noticeMessage = L10n.text(
                "Tu es déconnecté. Ton journal local reste intact.",
                "You are signed out. Your local journal remains unchanged."
            )
        } catch {
            errorMessage = message(for: error)
        }
    }

    func finishRemoteAccountDeletion() {
        do {
            try authenticationService.signOut()
        } catch {
            // The backend may already have removed the Auth user; local state must still be closed.
        }
        profile = nil
        sessionState = .signedOut
        clearMessages()
    }

    func clearMessages() {
        errorMessage = nil
        noticeMessage = nil
    }

    private func performAuthentication(
        operation: () async throws -> AuthenticatedAccount
    ) async -> Bool {
        guard !isWorking else { return false }

        clearMessages()
        isWorking = true
        defer { isWorking = false }

        do {
            let account = try await operation()
            sessionState = .signedIn(account)
            await loadProfile(for: account)
            return true
        } catch AuthenticationServiceError.cancelled {
            noticeMessage = L10n.text(
                "Connexion Google annulée.",
                "Google sign-in canceled."
            )
            return false
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    private func loadProfile(for account: AuthenticatedAccount) async {
        if profile?.uid == account.uid {
            return
        }

        do {
            profile = try await profileService.createOrLoadProfile(for: account)
        } catch {
            errorMessage = L10n.text(
                "Le compte est connecté, mais le profil Body X n’a pas pu être chargé. Vérifie les règles Firestore et ta connexion.",
                "The account is signed in, but the Body X profile could not be loaded. Check Firestore rules and your connection."
            )
        }
    }

    private func message(for error: Error) -> String {
        guard let serviceError = error as? AuthenticationServiceError else {
            return L10n.text(
                "Une erreur inattendue est survenue. Réessaie.",
                "An unexpected error occurred. Please try again."
            )
        }

        switch serviceError {
        case .cancelled:
            return L10n.text("Connexion annulée.", "Sign-in canceled.")
        case .googleSignInUnavailable:
            return L10n.text(
                "Google Sign-In n’est pas lié à la cible Body X.",
                "Google Sign-In is not linked to the Body X target."
            )
        case .missingGoogleClientID:
            return L10n.text(
                "Le CLIENT_ID Google est absent de GoogleService-Info.plist.",
                "The Google CLIENT_ID is missing from GoogleService-Info.plist."
            )
        case .presentationUnavailable:
            return L10n.text(
                "Impossible d’ouvrir la connexion Google pour le moment.",
                "Unable to present Google sign-in right now."
            )
        case .missingGoogleIDToken:
            return L10n.text(
                "Google n’a pas fourni de jeton d’identification valide.",
                "Google did not provide a valid ID token."
            )
        case .emailAlreadyInUse:
            return L10n.text(
                "Cette adresse e-mail est déjà utilisée.",
                "This email address is already in use."
            )
        case .invalidCredentials:
            return L10n.text(
                "Adresse e-mail ou mot de passe incorrect.",
                "Incorrect email address or password."
            )
        case .invalidEmail:
            return L10n.text(
                "L’adresse e-mail n’est pas valide.",
                "The email address is invalid."
            )
        case .weakPassword:
            return L10n.text(
                "Le mot de passe est trop faible.",
                "The password is too weak."
            )
        case .accountExistsWithDifferentProvider:
            return L10n.text(
                "Un compte existe déjà avec cette adresse via une autre méthode. Connecte-toi d’abord avec cette méthode avant de lier Google.",
                "An account already exists for this email with another provider. Sign in with that method before linking Google."
            )
        case .userDisabled:
            return L10n.text(
                "Ce compte a été désactivé.",
                "This account has been disabled."
            )
        case .tooManyRequests:
            return L10n.text(
                "Trop de tentatives. Attends quelques instants avant de réessayer.",
                "Too many attempts. Wait a moment before trying again."
            )
        case .networkUnavailable:
            return L10n.text(
                "Connexion réseau indisponible.",
                "Network connection unavailable."
            )
        case .unknown:
            return L10n.text(
                "Impossible de terminer l’authentification.",
                "Unable to complete authentication."
            )
        }
    }

    private static func normalizedEmail(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
