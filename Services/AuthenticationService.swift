import Foundation
import UIKit
import FirebaseAuth
import FirebaseCore

#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

enum AuthenticationServiceError: Error, Equatable {
    case cancelled
    case googleSignInUnavailable
    case missingGoogleClientID
    case presentationUnavailable
    case missingGoogleIDToken
    case emailAlreadyInUse
    case invalidCredentials
    case invalidEmail
    case weakPassword
    case accountExistsWithDifferentProvider
    case userDisabled
    case tooManyRequests
    case networkUnavailable
    case unknown
}

@MainActor
protocol AuthenticationService: AnyObject {
    var currentAccount: AuthenticatedAccount? { get }

    func startObserving(_ handler: @escaping @MainActor (AuthenticatedAccount?) -> Void)
    func signIn(email: String, password: String) async throws -> AuthenticatedAccount
    func createAccount(email: String, password: String) async throws -> AuthenticatedAccount
    func signInWithGoogle() async throws -> AuthenticatedAccount
    func sendPasswordReset(email: String) async throws
    func sendEmailVerification() async throws
    func signOut() throws
}

@MainActor
final class FirebaseAuthenticationService: AuthenticationService {
    private var authStateHandle: AuthStateDidChangeListenerHandle?

    var currentAccount: AuthenticatedAccount? {
        Auth.auth().currentUser.map(Self.makeAccount)
    }

    func startObserving(_ handler: @escaping @MainActor (AuthenticatedAccount?) -> Void) {
        guard authStateHandle == nil else {
            handler(currentAccount)
            return
        }

        authStateHandle = Auth.auth().addStateDidChangeListener { _, user in
            let account = user.map(Self.makeAccount)
            Task { @MainActor in
                handler(account)
            }
        }
    }

    func signIn(email: String, password: String) async throws -> AuthenticatedAccount {
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            return Self.makeAccount(from: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    func createAccount(email: String, password: String) async throws -> AuthenticatedAccount {
        do {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            try await result.user.sendEmailVerification()
            return Self.makeAccount(from: result.user)
        } catch {
            throw Self.map(error)
        }
    }

    func signInWithGoogle() async throws -> AuthenticatedAccount {
#if canImport(GoogleSignIn)
        guard let clientID = FirebaseApp.app()?.options.clientID, !clientID.isEmpty else {
            throw AuthenticationServiceError.missingGoogleClientID
        }
        guard let presentingViewController = UIApplication.shared.bodyXTopViewController else {
            throw AuthenticationServiceError.presentationUnavailable
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)

        do {
            let signInResult: GIDSignInResult = try await withCheckedThrowingContinuation { continuation in
                GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController) { result, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let result {
                        continuation.resume(returning: result)
                    } else {
                        continuation.resume(throwing: AuthenticationServiceError.unknown)
                    }
                }
            }

            guard let idToken = signInResult.user.idToken?.tokenString else {
                throw AuthenticationServiceError.missingGoogleIDToken
            }

            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: signInResult.user.accessToken.tokenString
            )
            let authResult = try await Auth.auth().signIn(with: credential)
            return Self.makeAccount(from: authResult.user)
        } catch {
            let nsError = error as NSError
            if nsError.domain == "com.google.GIDSignIn", nsError.code == -5 {
                throw AuthenticationServiceError.cancelled
            }
            if let serviceError = error as? AuthenticationServiceError {
                throw serviceError
            }
            throw Self.map(error)
        }
#else
        throw AuthenticationServiceError.googleSignInUnavailable
#endif
    }

    func sendPasswordReset(email: String) async throws {
        do {
            try await Auth.auth().sendPasswordReset(withEmail: email)
        } catch {
            throw Self.map(error)
        }
    }

    func sendEmailVerification() async throws {
        guard let user = Auth.auth().currentUser else {
            throw AuthenticationServiceError.invalidCredentials
        }

        do {
            try await user.sendEmailVerification()
        } catch {
            throw Self.map(error)
        }
    }

    func signOut() throws {
#if canImport(GoogleSignIn)
        GIDSignIn.sharedInstance.signOut()
#endif
        do {
            try Auth.auth().signOut()
        } catch {
            throw Self.map(error)
        }
    }

    private static func makeAccount(from user: User) -> AuthenticatedAccount {
        AuthenticatedAccount(
            uid: user.uid,
            email: user.email,
            displayName: user.displayName,
            photoURL: user.photoURL,
            isEmailVerified: user.isEmailVerified,
            providerIDs: Set(user.providerData.map(\.providerID))
        )
    }

    private static func map(_ error: Error) -> AuthenticationServiceError {
        if let serviceError = error as? AuthenticationServiceError {
            return serviceError
        }

        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain else {
            return .unknown
        }

        switch nsError.code {
        case AuthErrorCode.emailAlreadyInUse.rawValue:
            return .emailAlreadyInUse
        case AuthErrorCode.wrongPassword.rawValue,
             AuthErrorCode.invalidCredential.rawValue,
             AuthErrorCode.userNotFound.rawValue:
            return .invalidCredentials
        case AuthErrorCode.invalidEmail.rawValue:
            return .invalidEmail
        case AuthErrorCode.weakPassword.rawValue:
            return .weakPassword
        case AuthErrorCode.accountExistsWithDifferentCredential.rawValue:
            return .accountExistsWithDifferentProvider
        case AuthErrorCode.userDisabled.rawValue:
            return .userDisabled
        case AuthErrorCode.tooManyRequests.rawValue:
            return .tooManyRequests
        case AuthErrorCode.networkError.rawValue:
            return .networkUnavailable
        default:
            return .unknown
        }
    }
}

private extension UIApplication {
    var bodyXTopViewController: UIViewController? {
        guard let rootViewController = connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)?
            .rootViewController else {
            return nil
        }

        return rootViewController.bodyXTopmostPresentedViewController
    }
}

private extension UIViewController {
    var bodyXTopmostPresentedViewController: UIViewController {
        if let presentedViewController {
            return presentedViewController.bodyXTopmostPresentedViewController
        }
        if let navigationController = self as? UINavigationController,
           let visibleViewController = navigationController.visibleViewController {
            return visibleViewController.bodyXTopmostPresentedViewController
        }
        if let tabBarController = self as? UITabBarController,
           let selectedViewController = tabBarController.selectedViewController {
            return selectedViewController.bodyXTopmostPresentedViewController
        }
        return self
    }
}
