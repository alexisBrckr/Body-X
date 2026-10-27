import SwiftUI

struct SignUpView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var passwordConfirmation = ""
    @State private var acceptsTerms = false
    @State private var validationMessage: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case email
        case password
        case confirmation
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
                    .accessibilityIdentifier("signup.email")

                SecureField(L10n.text("Mot de passe", "Password"), text: $password)
                    .textContentType(.newPassword)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.next)
                    .onSubmit {
                        focusedField = .confirmation
                    }
                    .accessibilityIdentifier("signup.password")

                SecureField(
                    L10n.text("Confirmer le mot de passe", "Confirm password"),
                    text: $passwordConfirmation
                )
                .textContentType(.newPassword)
                .focused($focusedField, equals: .confirmation)
                .submitLabel(.done)
                .accessibilityIdentifier("signup.passwordConfirmation")

                Toggle(
                    L10n.text(
                        "J’accepte les conditions et la politique de confidentialité.",
                        "I accept the terms and privacy policy."
                    ),
                    isOn: $acceptsTerms
                )
                .tint(.themeAccent)
                .accessibilityIdentifier("signup.acceptTerms")

                Button {
                    createAccount()
                } label: {
                    HStack {
                        Spacer()
                        if authentication.isWorking {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(L10n.text("Créer mon compte", "Create my account"))
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)
                .disabled(authentication.isWorking)
                .accessibilityIdentifier("signup.submit")
            } header: {
                Text(L10n.text("Inscription", "Sign up"))
            } footer: {
                Text(L10n.text(
                    "Utilise au moins 8 caractères. Body X ne stocke jamais ton mot de passe.",
                    "Use at least 8 characters. Body X never stores your password."
                ))
            }

            Section {
                GoogleAuthenticationButton(isLoading: authentication.isWorking) {
                    continueWithGoogle()
                }

                if !acceptsTerms {
                    Text(L10n.text(
                        "Accepte d’abord les conditions pour créer un compte avec Google.",
                        "Accept the terms first to create an account with Google."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.text("Ou continuer avec", "Or continue with"))
            }

            Section {
                AuthenticationFeedbackView(
                    errorMessage: validationMessage ?? authentication.errorMessage,
                    noticeMessage: authentication.noticeMessage
                )
            }

            Section {
                Text(L10n.text(
                    "Le compte est facultatif. Aucune rencontre, photo privée, note ou position GPS n’est envoyée lors de l’inscription.",
                    "An account is optional. No encounter, private photo, note, or GPS location is sent during sign-up."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L10n.text("Créer un compte", "Create an account"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(authentication.isWorking)
        .onAppear {
            authentication.clearMessages()
        }
    }

    private func createAccount() {
        validationMessage = validationError
        guard validationMessage == nil, !authentication.isWorking else { return }
        focusedField = nil

        Task {
            let didCreateAccount = await authentication.createAccount(
                email: email,
                password: password
            )
            clearPasswords()
            if didCreateAccount {
                dismiss()
            }
        }
    }

    private func continueWithGoogle() {
        validationMessage = acceptsTerms
            ? nil
            : L10n.text(
                "Tu dois accepter les conditions avant de continuer.",
                "You must accept the terms before continuing."
            )
        guard validationMessage == nil,
              authentication.isGoogleSignInAvailable,
              !authentication.isWorking else {
            return
        }

        focusedField = nil
        clearPasswords()

        Task {
            if await authentication.signInWithGoogle() {
                dismiss()
            }
        }
    }

    private var validationError: String? {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedEmail.isEmpty, normalizedEmail.contains("@") else {
            return L10n.text(
                "Saisis une adresse e-mail valide.",
                "Enter a valid email address."
            )
        }
        guard password.count >= 8 else {
            return L10n.text(
                "Le mot de passe doit contenir au moins 8 caractères.",
                "The password must contain at least 8 characters."
            )
        }
        guard password == passwordConfirmation else {
            return L10n.text(
                "Les mots de passe ne correspondent pas.",
                "The passwords do not match."
            )
        }
        guard acceptsTerms else {
            return L10n.text(
                "Tu dois accepter les conditions avant de créer un compte.",
                "You must accept the terms before creating an account."
            )
        }
        return nil
    }

    private func clearPasswords() {
        password = ""
        passwordConfirmation = ""
    }
}
