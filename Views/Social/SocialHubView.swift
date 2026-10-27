import SwiftUI

struct SocialHubView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(SocialProfileViewModel.self) private var socialProfile
    @Environment(FollowViewModel.self) private var follows

    var body: some View {
        List {
            if authentication.account == nil {
                ContentUnavailableView(
                    L10n.text("Compte requis", "Account required"),
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text(L10n.text(
                        "Le journal reste disponible sans compte. Connecte-toi uniquement pour utiliser l’espace social.",
                        "The journal remains available without an account. Sign in only to use the social area."
                    ))
                )
            } else if socialProfile.isLoading {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else {
                profileSection
                navigationSections
                privacyReminder
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.text("Espace social", "Social space"))
        .refreshable {
            await follows.refresh()
        }
    }

    @ViewBuilder
    private var profileSection: some View {
        Section {
            if let profile = socialProfile.profile {
                NavigationLink {
                    SocialProfileEditorView()
                } label: {
                    SocialProfileRow(profile: profile)
                }
                .accessibilityIdentifier("social.editProfile")
            } else {
                NavigationLink {
                    SocialProfileEditorView()
                } label: {
                    Label(
                        L10n.text("Créer ton profil social", "Create your social profile"),
                        systemImage: "person.crop.circle.badge.plus"
                    )
                    .foregroundStyle(Color.themeAccent)
                }
                .accessibilityIdentifier("social.createProfile")

                Text(L10n.text(
                    "Ton compte n’est pas recherchable tant que tu n’as pas choisi de pseudonyme.",
                    "Your account cannot be found until you choose a username."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.text("Mon profil social", "My social profile"))
        }
    }

    @ViewBuilder
    private var navigationSections: some View {
        if socialProfile.profile != nil {
            Section(L10n.text("Découvrir", "Discover")) {
                NavigationLink {
                    UserSearchView()
                } label: {
                    Label(L10n.text("Rechercher des utilisateurs", "Search users"), systemImage: "magnifyingglass")
                }
            }

            Section(L10n.text("Abonnements privés", "Private follows")) {
                NavigationLink {
                    FollowProfilesView(mode: .followers)
                } label: {
                    LabeledContent(
                        L10n.text("Abonnés", "Followers"),
                        value: follows.counts.map { "\($0.followerCount)" } ?? "—"
                    )
                }

                NavigationLink {
                    FollowProfilesView(mode: .following)
                } label: {
                    LabeledContent(
                        L10n.text("Abonnements", "Following"),
                        value: follows.counts.map { "\($0.followingCount)" } ?? "—"
                    )
                }

                NavigationLink {
                    FollowRequestsView()
                } label: {
                    LabeledContent(
                        L10n.text("Demandes", "Requests"),
                        value: "\(follows.receivedRequests.count)"
                    )
                }
            }

            Section(L10n.text("Confidentialité", "Privacy")) {
                NavigationLink {
                    StatisticsPrivacyView()
                } label: {
                    Label(
                        L10n.text("Statistiques visibles", "Visible statistics"),
                        systemImage: "chart.bar.xaxis"
                    )
                }
            }
        }
    }

    private var privacyReminder: some View {
        Section {
            Label(
                L10n.text("Compte toujours privé", "Always-private account"),
                systemImage: "lock.fill"
            )
            .foregroundStyle(Color.themeAccent)

            Text(L10n.text(
                "Aucune rencontre, personne, photo, adresse ou note privée n’est accessible depuis l’espace social.",
                "No encounter, person, photo, address, or private note is accessible from the social area."
            ))
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

struct SocialProfileRow: View {
    let profile: SocialProfile

    var body: some View {
        HStack(spacing: 12) {
            SocialAvatarView(
                emoji: profile.avatarEmoji,
                colorHex: profile.avatarColorHex,
                displayName: profile.displayName
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(profile.displayName)
                    .font(.headline)
                Text("@\(profile.username)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.text("Compte privé", "Private account"))
        }
    }
}
