import SwiftUI

struct SocialStatusSection: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(SocialProfileViewModel.self) private var socialProfile
    @Environment(FollowViewModel.self) private var follows

    var body: some View {
        Section(L10n.text("Social privé", "Private social")) {
            if authentication.isSignedIn {
                NavigationLink {
                    SocialHubView()
                } label: {
                    Label(
                        socialProfile.profile == nil
                            ? L10n.text("Profil à terminer", "Profile incomplete")
                            : L10n.text("Mon espace social", "My social space"),
                        systemImage: socialProfile.profile == nil
                            ? "person.crop.circle.badge.exclamationmark"
                            : "person.2.fill"
                    )
                    .foregroundStyle(socialProfile.profile == nil ? Color.orange : Color.primary)
                }
                .accessibilityIdentifier("social.hub")

                if socialProfile.profile != nil {
                    NavigationLink {
                        UserSearchView()
                    } label: {
                        Label(L10n.text("Rechercher", "Search"), systemImage: "magnifyingglass")
                    }

                    NavigationLink {
                        FollowRequestsView()
                    } label: {
                        HStack {
                            Label(L10n.text("Demandes", "Requests"), systemImage: "person.crop.circle.badge.clock")
                            Spacer()
                            Text("\(follows.receivedRequests.count)")
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        StatisticsPrivacyView()
                    } label: {
                        Label(
                            L10n.text("Confidentialité des statistiques", "Statistics privacy"),
                            systemImage: "lock.chart.bar"
                        )
                    }
                }
            } else {
                Text(L10n.text(
                    "Crée un compte depuis la section Compte Body X pour accéder aux profils et abonnements privés.",
                    "Create an account in the Body X Account section to access private profiles and follows."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}
