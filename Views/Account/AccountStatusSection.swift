import SwiftUI

struct AccountStatusSection: View {
    @Environment(AuthenticationViewModel.self) private var authentication

    var body: some View {
        Section(L10n.text("Compte Body X", "Body X Account")) {
            switch authentication.sessionState {
            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text(L10n.text("Vérification de la session…", "Checking session…"))
                        .foregroundStyle(.secondary)
                }

            case .signedOut:
                NavigationLink {
                    SignInView()
                } label: {
                    Label(
                        L10n.text("Se connecter", "Sign in"),
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                }
                .accessibilityIdentifier("account.signIn")

                NavigationLink {
                    SignUpView()
                } label: {
                    Label(
                        L10n.text("Créer un compte", "Create an account"),
                        systemImage: "person.crop.circle.badge.plus"
                    )
                }
                .accessibilityIdentifier("account.signUp")

                Text(L10n.text(
                    "Le compte est facultatif. Ton journal reste chiffré sur cet appareil et n’est jamais envoyé à Firebase.",
                    "An account is optional. Your journal remains encrypted on this device and is never sent to Firebase."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)

            case .signedIn(let account):
                NavigationLink {
                    AccountView()
                } label: {
                    AccountStatusLabel(
                        displayName: authentication.profile?.displayName ?? account.displayName,
                        email: account.email,
                        usesGoogle: account.usesGoogle
                    )
                }
            }
        }
    }
}

private struct AccountStatusLabel: View {
    let displayName: String?
    let email: String?
    let usesGoogle: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: usesGoogle ? "person.crop.circle.badge.checkmark" : "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.themeAccent)

            VStack(alignment: .leading, spacing: 2) {
                Text(resolvedDisplayName)
                    .font(.body.weight(.semibold))

                if let email, !email.isEmpty {
                    Text(email)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var resolvedDisplayName: String {
        guard let displayName, !displayName.isEmpty else {
            return L10n.text("Compte connecté", "Signed-in account")
        }
        return displayName
    }
}
