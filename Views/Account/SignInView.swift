import SwiftUI

struct SignInView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @FocusState private var focusedField: Field?

    private enum Field {
        case email
        case password
    }

    var body: some View {
        Form {
            Section {
                TextField(L10n.text("Adresse e-mail", "Email address"), text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit {
                        focusedField = .password
                    }
                    .accessibilityIdentifier("signin.email")

                SecureField(L10n.text("Mot de passe", "Password"), text: $password)
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit {
                        signInWithEmail()
                    }
                    .accessibilityIdentifier("signin.password")

                Button {
                    signInWithEmail()
                } label: {
                    HStack {
                        Spacer()
                        if authentication.isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(L10n.text("Se connecter", "Sign in"))
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)
                .disabled(!canSubmit || authentication.isWorking)
                .accessibilityIdentifier("signin.submit")

                Button(L10n.text("Mot de passe oublié ?", "Forgot password?")) {
                    Task {
                        _ = await authentication.sendPasswordReset(email: email)
                    }
                }
                .disabled(email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || authentication.isWorking)
            } header: {
                Text(L10n.text("Compte Body X", "Body X Account"))
            }

            Section {
                GoogleAuthenticationButton(isLoading: authentication.isWorking) {
                    signInWithGoogle()
                }
            } header: {
                Text(L10n.text("Ou continuer avec", "Or continue with"))
            }

            Section {
                AuthenticationFeedbackView(
                    errorMessage: authentication.errorMessage,
                    noticeMessage: authentication.noticeMessage
                )
            }

            Section {
                Text(L10n.text(
                    "La connexion au compte est distincte du verrouillage privé de Body X. Tes rencontres restent uniquement dans le stockage local chiffré.",
                    "Account sign-in is separate from Body X’s private lock. Your encounters remain only in encrypted local storage."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L10n.text("Connexion", "Sign in"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(authentication.isWorking)
        .onAppear {
            authentication.clearMessages()
        }
    }

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.isEmpty
    }

    private func signInWithEmail() {
        guard canSubmit, !authentication.isWorking else { return }
        focusedField = nil

        Task {
            let didSignIn = await authentication.signIn(email: email, password: password)
            password = ""
            if didSignIn {
                dismiss()
            }
        }
    }

    private func signInWithGoogle() {
        guard authentication.isGoogleSignInAvailable, !authentication.isWorking else { return }
        focusedField = nil
        password = ""

        Task {
            if await authentication.signInWithGoogle() {
                dismiss()
            }
        }
    }
}
