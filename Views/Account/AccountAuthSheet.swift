import SwiftUI
import AuthenticationServices
import CryptoKit
import Security

/// Connexion, création de compte et mot de passe oublié dans une seule feuille.
struct AccountAuthSheet: View {
    @EnvironmentObject private var session: SessionCoordinator
    @EnvironmentObject private var vm: EncounterViewModel
    @EnvironmentObject private var sync: SyncCoordinator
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
    // Changement de compte sur un appareil dont le journal appartient à un autre compte.
    @State private var backupItems: [Any] = []
    @State private var showBackupShare = false
    @State private var didBackup = false
    @State private var showEraseConfirm = false
    @FocusState private var focusedField: Field?
    @Environment(\.colorScheme) private var colorScheme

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
        ZStack(alignment: .topTrailing) {
            Color.themeBlack.ignoresSafeArea()
            RadialGradient(colors: [Color.themeViolet.opacity(0.22), .clear],
                           center: .top, startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    hero
                    if mode != .forgotPassword {
                        VStack(spacing: 12) {
                            SignInWithAppleButton(.continue) { request in
                                appleNonce = AppleNonce.random()
                                request.requestedScopes = [.email]
                                request.nonce = AppleNonce.sha256(appleNonce)
                            } onCompletion: { result in
                                Task { await handleApple(result) }
                            }
                            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                            .frame(height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .disabled(isWorking)

                            Button {
                                Task { await signInWithGoogle() }
                            } label: {
                                HStack(spacing: 10) {
                                    Text("G").font(.system(size: 21, weight: .bold, design: .rounded))
                                        .foregroundStyle(LinearGradient(colors: [.blue, .red, .yellow, .green],
                                                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                                    Text(L10n.text("Continuer avec Google", "Continue with Google"))
                                        .font(.system(size: 17, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundColor(.black)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.black.opacity(0.12), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(isWorking)
                        }
                        orDivider
                    }

                    VStack(spacing: 12) {
                        field {
                            TextField(L10n.text("E-mail", "Email"), text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($focusedField, equals: .email)
                        }
                        if mode != .forgotPassword {
                            field {
                                SecureField(L10n.text("Mot de passe", "Password"), text: $password)
                                    .textContentType(mode == .signUp ? .newPassword : .password)
                                    .focused($focusedField, equals: .password)
                            }
                        }
                        if mode == .signUp {
                            Text(L10n.text("8 caractères minimum.", "At least 8 characters."))
                                .font(.footnote).foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if let errorMessage { notice(errorMessage, color: .red, icon: "exclamationmark.circle.fill") }
                    if journalConflict { switchAccountBox }
                    if let infoMessage { notice(infoMessage, color: .themeAccent, icon: "envelope.badge.fill") }

                    Button {
                        Task { await submit() }
                    } label: {
                        Group {
                            if isWorking { ProgressView().tint(.white) } else { Text(primaryTitle).font(.headline) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundColor(.white)
                        .background(LinearGradient(colors: [.themeAccent, .themePink],
                                                   startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .opacity(canSubmit ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)

                    VStack(spacing: 10) {
                        switch mode {
                        case .signIn:
                            Button(L10n.text("Mot de passe oublié ?", "Forgot password?")) { switchMode(.forgotPassword) }
                            Button(L10n.text("Pas de compte ? Créer un compte", "No account? Create one")) { switchMode(.signUp) }
                        case .signUp, .forgotPassword:
                            Button(L10n.text("J'ai déjà un compte", "I already have an account")) { switchMode(.signIn) }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 24)
                .padding(.top, 36)
                .padding(.bottom, 32)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)

            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundColor(.secondary)
                    .padding(16)
            }
            .accessibilityLabel(L10n.text("Fermer", "Close"))
        }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            Image("BodyXLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 92, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.themeSilver.opacity(0.35), lineWidth: 1))
                .shadow(color: Color.themeViolet.opacity(0.45), radius: 24, y: 10)
            VStack(spacing: 6) {
                Text("BODY X")
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .tracking(3).foregroundColor(.themeSilver)
                Text(title).font(.system(size: 30, weight: .bold, design: .rounded))
            }
            Text(subtitle)
                .font(.subheadline).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 18).padding(.bottom, 6)
    }

    private var orDivider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
            Text(L10n.text("ou", "or")).font(.footnote).foregroundColor(.secondary)
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
        }
    }

    private func field<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1))
    }

    // MARK: Changement de compte

    private var journalConflict: Bool {
        errorMessage == AccountError.journalLinkedToAnotherAccount.localizedMessage
    }

    private var journalIsEmpty: Bool { vm.encounters.isEmpty && vm.persons.isEmpty }

    private var switchAccountBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("Utiliser un autre compte sur cet appareil", "Use another account on this device"))
                .font(.subheadline.weight(.semibold))
            Text(journalIsEmpty
                 ? L10n.text("Le journal de cet appareil est vide : tu peux passer à l'autre compte.",
                             "This device's journal is empty: you can switch to the other account.")
                 : L10n.text("1. Sauvegarde le journal dans un fichier. 2. Efface-le de cet appareil. Le journal du premier compte reste sur le serveur s'il y est synchronisé ; il n'est jamais supprimé là-bas.",
                             "1. Back the journal up to a file. 2. Erase it from this device. The first account's journal stays on the server if it is synced; it is never deleted there."))
                .font(.footnote).foregroundColor(.secondary)
            if !journalIsEmpty {
                Button {
                    do {
                        let url = try BodyXTransferFile
                            .current(persons: vm.persons, encounters: vm.encounters)
                            .writeTemporaryBackup(timestamp: ISO8601DateFormatter().string(from: Date()))
                        backupItems = [url]
                        showBackupShare = true
                    } catch {
                        errorMessage = L10n.text("Impossible de créer la sauvegarde. Rien n'a été effacé.",
                                                 "Could not create the backup. Nothing was erased.")
                    }
                } label: {
                    Label(didBackup ? L10n.text("Sauvegarder à nouveau", "Back up again")
                                    : L10n.text("1. Sauvegarder le journal", "1. Back up the journal"),
                          systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            Button(role: .destructive) {
                showEraseConfirm = true
            } label: {
                Label(journalIsEmpty ? L10n.text("Passer à l'autre compte", "Switch account")
                                     : L10n.text("2. Effacer le journal de cet appareil", "2. Erase this device's journal"),
                      systemImage: "trash")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!journalIsEmpty && !didBackup)
        }
        .padding(12)
        .background(Color.themeAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .sheet(isPresented: $showBackupShare, onDismiss: { backupItems = [] }) {
            if !backupItems.isEmpty {
                ActivityShareSheet(activityItems: backupItems) { completed in
                    if completed { didBackup = true }
                }
            }
        }
        .confirmationDialog(
            L10n.text("Effacer le journal de cet appareil ?", "Erase this device's journal?"),
            isPresented: $showEraseConfirm, titleVisibility: .visible
        ) {
            Button(L10n.text("Effacer et changer de compte", "Erase and switch account"), role: .destructive) {
                eraseJournalAndUnlink()
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("Vérifie que le fichier de sauvegarde est bien enregistré (Fichiers, AirDrop…). Rien n'est supprimé sur le serveur.",
                           "Make sure the backup file is saved (Files, AirDrop…). Nothing is deleted on the server."))
        }
    }

    private func eraseJournalAndUnlink() {
        let previousUID = session.linkedAccountUID
        guard vm.eraseJournalForAccountSwitch() else {
            errorMessage = L10n.text("L'effacement a échoué. Ton journal n'a pas été modifié.",
                                     "Erasing failed. Your journal was not changed.")
            return
        }
        BodyXTransferFile.profileDefaultsKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        // L'ancien compte repartira d'un état vierge s'il revient : aucune suppression n'est envoyée.
        if let previousUID { sync.resetSyncState(uid: previousUID) }
        do {
            try session.unlinkJournalAfterLocalErase()
            didBackup = false
            errorMessage = nil
            infoMessage = L10n.text("Journal effacé de cet appareil. Connecte-toi avec l'autre compte.",
                                    "Journal erased from this device. Sign in with the other account.")
        } catch {
            errorMessage = AccountError.unknown.localizedMessage
        }
    }

    private func notice(_ text: String, color: Color, icon: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundColor(color)
            Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var subtitle: String {
        switch mode {
        case .signIn: return L10n.text("Retrouve ton journal sur tous tes appareils.", "Find your journal on all your devices.")
        case .signUp: return L10n.text("Synchronise et retrouve tes amis.", "Sync and find your friends.")
        case .forgotPassword: return L10n.text("Entre ton e-mail pour recevoir un lien.", "Enter your email to get a link.")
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
