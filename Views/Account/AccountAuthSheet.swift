import SwiftUI
import AuthenticationServices
import CryptoKit
import Security

/// Connexion, création de compte et mot de passe oublié dans une seule feuille.
struct AccountAuthSheet: View {
    @EnvironmentObject private var session: SessionCoordinator
    @Environment(\.dismiss) private var dismiss

    private enum Mode { case signIn, signUp, forgotPassword }
    private enum Field { case email, password }

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var appleNonce = ""
    @FocusState private var focusedField: Field?

    var body: some View {
        Group {
            if case .pendingLink(let account) = session.state {
                LinkJournalContent(account: account)
                    .interactiveDismissDisabled()
            } else {
                authForm
            }
        }
        .tint(.themeAccent)
        .onChange(of: session.state) { _, newState in
            if case .signedIn = newState { dismiss() }
        }
    }

    private var authForm: some View {
        NavigationStack {
            List {
                Section {
                    TextField(L10n.text("E-mail", "Email"), text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .email)
                    if mode != .forgotPassword {
                        SecureField(L10n.text("Mot de passe", "Password"), text: $password)
                            .textContentType(mode == .signUp ? .newPassword : .password)
                            .focused($focusedField, equals: .password)
                    }
                } footer: {
                    if mode == .signUp {
                        Text(L10n.text("8 caractères minimum.", "At least 8 characters."))
                    }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundColor(.red).font(.footnote) }
                }
                if let infoMessage {
                    Section { Text(infoMessage).font(.footnote) }
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if isWorking { ProgressView() } else { Text(primaryTitle).font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }

                if mode != .forgotPassword {
                    Section {
                        SignInWithAppleButton(.continue) { request in
                            appleNonce = AppleNonce.random()
                            request.requestedScopes = [.email]
                            request.nonce = AppleNonce.sha256(appleNonce)
                        } onCompletion: { result in
                            Task { await handleApple(result) }
                        }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 46)
                        .disabled(isWorking)

                        Button {
                            Task { await signInWithGoogle() }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "globe")
                                Text(L10n.text("Continuer avec Google", "Continue with Google"))
                                    .font(.system(size: 19, weight: .medium))
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.black)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.35), lineWidth: 1))
                        .disabled(isWorking)
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    switch mode {
                    case .signIn:
                        Button(L10n.text("Créer un compte", "Create an account")) { switchMode(.signUp) }
                        Button(L10n.text("Mot de passe oublié ?", "Forgot password?")) { switchMode(.forgotPassword) }
                    case .signUp, .forgotPassword:
                        Button(L10n.text("J'ai déjà un compte", "I already have an account")) { switchMode(.signIn) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Fermer", "Close")) { dismiss() }
                }
            }
        }
    }

    // MARK: - Contenu

    private var title: String {
        switch mode {
        case .signIn: return L10n.text("Connexion", "Sign in")
        case .signUp: return L10n.text("Créer un compte", "Create account")
        case .forgotPassword: return L10n.text("Mot de passe oublié", "Forgot password")
        }
    }

    private var primaryTitle: String {
        switch mode {
        case .signIn: return L10n.text("Se connecter", "Sign in")
        case .signUp: return L10n.text("Créer le compte", "Create account")
        case .forgotPassword: return L10n.text("Envoyer le lien", "Send link")
        }
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSubmit: Bool {
        guard !isWorking, trimmedEmail.contains("@"), trimmedEmail.count >= 5 else { return false }
        switch mode {
        case .forgotPassword: return true
        case .signIn: return !password.isEmpty
        case .signUp: return password.count >= 8
        }
    }

    private func switchMode(_ newMode: Mode) {
        mode = newMode
        password = ""
        errorMessage = nil
        infoMessage = nil
    }

    // MARK: - Actions

    private func submit() async {
        isWorking = true
        errorMessage = nil
        infoMessage = nil
        defer { isWorking = false }
        do {
            switch mode {
            case .signIn:
                try await session.signIn(email: trimmedEmail, password: password)
            case .signUp:
                try await session.createAccount(email: trimmedEmail, password: password)
            case .forgotPassword:
                try await session.sendPasswordReset(email: trimmedEmail)
                infoMessage = L10n.text(
                    "Si un compte existe avec cet e-mail, un lien de réinitialisation vient d'être envoyé.",
                    "If an account exists for this email, a reset link has just been sent.")
            }
        } catch AccountError.emailConfirmationRequired {
            infoMessage = L10n.text(
                "Vérifie ta boîte mail et confirme ton adresse, puis reviens te connecter.",
                "Check your inbox and confirm your address, then come back to sign in.")
            mode = .signIn
            password = ""
        } catch let error as AccountError {
            errorMessage = error.localizedMessage
        } catch {
            errorMessage = AccountError.unknown.localizedMessage
        }
    }

    private func signInWithGoogle() async {
        errorMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.signInWithGoogle(redirectURL: GoogleWebAuth.redirectURL) { url in
                try await GoogleWebAuth.authenticate(url)
            }
        } catch AccountError.cancelled {
            // L'utilisateur a fermé la feuille : rien à afficher.
        } catch let error as AccountError {
            errorMessage = error.localizedMessage
        } catch {
            errorMessage = AccountError.unknown.localizedMessage
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = AccountError.unknown.localizedMessage
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = AccountError.unknown.localizedMessage
                return
            }
            isWorking = true
            defer { isWorking = false }
            do {
                try await session.signInWithApple(idToken: idToken, nonce: appleNonce)
            } catch let error as AccountError {
                errorMessage = error.localizedMessage
            } catch {
                errorMessage = AccountError.unknown.localizedMessage
            }
        }
    }
}

// MARK: - Messages

extension AccountError {
    var localizedMessage: String {
        switch self {
        case .journalLinkedToAnotherAccount:
            return L10n.text("Le journal de cet appareil appartient à un autre compte. Connecte-toi avec ce compte, ou sauvegarde puis efface le journal local avant d'en utiliser un autre.",
                             "This device's journal belongs to another account. Sign in with that account, or back up and erase the local journal before using another one.")
        case .invalidCredentials:
            return L10n.text("E-mail ou mot de passe incorrect.", "Incorrect email or password.")
        case .emailAlreadyInUse:
            return L10n.text("Un compte existe déjà avec cet e-mail.", "An account already exists with this email.")
        case .weakPassword:
            return L10n.text("Mot de passe trop faible.", "Password too weak.")
        case .emailConfirmationRequired:
            return L10n.text("Confirme ton e-mail avant de te connecter.", "Confirm your email before signing in.")
        case .network:
            return L10n.text("Connexion impossible. Vérifie ta connexion Internet.", "Could not connect. Check your internet connection.")
        case .cancelled:
            return L10n.text("Opération annulée.", "Operation cancelled.")
        case .unknown:
            return L10n.text("Une erreur est survenue. Réessaie.", "Something went wrong. Please try again.")
        }
    }
}

// MARK: - Nonce Sign in with Apple

enum AppleNonce {
    /// Valeur aléatoire envoyée telle quelle à Supabase ; Apple reçoit son empreinte SHA-256.
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
                return UUID().uuidString + UUID().uuidString
            }
            for byte in bytes where result.count < length && byte < charset.count * (256 / charset.count) {
                result.append(charset[Int(byte) % charset.count])
            }
        }
        return result
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Google (OAuth via Supabase)

@MainActor
enum GoogleWebAuth {
    static let scheme = "bodyx"
    static let redirectURL = URL(string: "bodyx://auth-callback")!

    private final class Context: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            return scene?.keyWindow ?? scene?.windows.first ?? ASPresentationAnchor()
        }
    }

    private static var context = Context()
    private static var current: ASWebAuthenticationSession?

    static func authenticate(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let webSession = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                current = nil
                if let callback {
                    continuation.resume(returning: callback)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    continuation.resume(throwing: AccountError.cancelled)
                } else {
                    continuation.resume(throwing: AccountError.unknown)
                }
            }
            webSession.presentationContextProvider = context
            webSession.prefersEphemeralWebBrowserSession = false
            current = webSession
            if !webSession.start() {
                current = nil
                continuation.resume(throwing: AccountError.unknown)
            }
        }
    }
}
