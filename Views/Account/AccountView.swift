import SwiftUI

struct AccountView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirmation = false
    @State private var showAccountDeletion = false

    var body: some View {
        List {
            if let account = authentication.account {
                AccountIdentitySection(
                    displayName: authentication.profile?.displayName ?? account.displayName,
                    email: account.email,
                    uid: account.uid,
                    usesGoogle: account.usesGoogle
                )

                if !account.isEmailVerified && !account.usesGoogle {
                    Section(L10n.text("Vérification", "Verification")) {
                        Label(
                            L10n.text(
                                "L’adresse e-mail n’est pas encore vérifiée.",
                                "The email address is not verified yet."
                            ),
                            systemImage: "envelope.badge.fill"
                        )
                        .foregroundStyle(.orange)

                        Button(L10n.text(
                            "Renvoyer l’e-mail de vérification",
                            "Resend verification email"
                        )) {
                            Task {
                                await authentication.resendEmailVerification()
                            }
                        }
                        .disabled(authentication.isWorking)
                    }
                }

                SynchronizationSection()

                Section {
                    AuthenticationFeedbackView(
                        errorMessage: authentication.errorMessage,
                        noticeMessage: authentication.noticeMessage
                    )
                }


                Section(L10n.text("Zone sensible", "Sensitive actions")) {
                    Button(role: .destructive) {
                        showAccountDeletion = true
                    } label: {
                        Label(
                            L10n.text("Supprimer définitivement le compte", "Permanently delete account"),
                            systemImage: "trash.fill"
                        )
                    }

                    Text(L10n.text(
                        "Le journal local n’est jamais supprimé sans un choix séparé et explicite.",
                        "The local journal is never deleted without a separate explicit choice."
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section {
                    Button(role: .destructive) {
                        showSignOutConfirmation = true
                    } label: {
                        Label(
                            L10n.text("Se déconnecter", "Sign out"),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                    }
                    .disabled(authentication.isWorking)

                    Text(L10n.text(
                        "La déconnexion ne supprime et ne modifie aucune rencontre locale.",
                        "Signing out does not delete or modify any local encounter."
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView(
                    L10n.text("Aucun compte connecté", "No signed-in account"),
                    systemImage: "person.crop.circle.badge.xmark"
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.text("Compte Body X", "Body X Account"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            authentication.clearMessages()
        }
        .confirmationDialog(
            L10n.text("Se déconnecter ?", "Sign out?"),
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.text("Se déconnecter", "Sign out"), role: .destructive) {
                authentication.signOut()
                dismiss()
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Ton journal local chiffré restera sur cet appareil.",
                "Your encrypted local journal will remain on this device."
            ))
        }
        .sheet(isPresented: $showAccountDeletion) {
            AccountDeletionView {
                authentication.finishRemoteAccountDeletion()
                showAccountDeletion = false
                dismiss()
            }
        }
    }
}

private struct AccountIdentitySection: View {
    let displayName: String?
    let email: String?
    let uid: String
    let usesGoogle: Bool

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.themeAccent)

                VStack(alignment: .leading, spacing: 4) {
                    Text(resolvedDisplayName)
                        .font(.headline)
                    if let email, !email.isEmpty {
                        Text(email)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)

            LabeledContent(
                L10n.text("Connexion", "Sign-in method"),
                value: usesGoogle ? "Google" : L10n.text("E-mail", "Email")
            )

            LabeledContent(L10n.text("Identifiant Firebase", "Firebase identifier")) {
                Text(shortIdentifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var resolvedDisplayName: String {
        guard let displayName, !displayName.isEmpty else {
            return L10n.text("Compte Body X", "Body X Account")
        }
        return displayName
    }

    private var shortIdentifier: String {
        guard uid.count > 12 else { return uid }
        return "\(uid.prefix(6))…\(uid.suffix(6))"
    }
}
