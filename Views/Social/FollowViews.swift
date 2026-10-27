import SwiftUI

enum FollowProfilesMode {
    case followers
    case following

    var title: String {
        switch self {
        case .followers: return L10n.text("Abonnés", "Followers")
        case .following: return L10n.text("Abonnements", "Following")
        }
    }
}

struct FollowProfilesView: View {
    @Environment(FollowViewModel.self) private var follows
    let mode: FollowProfilesMode

    var body: some View {
        List {
            if profiles.isEmpty {
                ContentUnavailableView(
                    mode == .followers
                        ? L10n.text("Aucun abonné", "No followers")
                        : L10n.text("Aucun abonnement", "Not following anyone"),
                    systemImage: "person.2.slash"
                )
            } else {
                ForEach(profiles) { profile in
                    NavigationLink {
                        SocialProfileDetailView(profile: profile)
                    } label: {
                        SocialProfileRow(profile: profile)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task {
                                switch mode {
                                case .followers:
                                    await follows.removeFollower(profile)
                                case .following:
                                    await follows.unfollow(profile)
                                }
                            }
                        } label: {
                            Label(
                                mode == .followers
                                    ? L10n.text("Retirer", "Remove")
                                    : L10n.text("Ne plus suivre", "Unfollow"),
                                systemImage: "person.badge.minus"
                            )
                        }
                    }
                }
            }
        }
        .navigationTitle(mode.title)
        .refreshable {
            await follows.refresh()
        }
    }

    private var profiles: [SocialProfile] {
        switch mode {
        case .followers: return follows.followers
        case .following: return follows.following
        }
    }
}

struct FollowRequestsView: View {
    @Environment(FollowViewModel.self) private var follows

    var body: some View {
        List {
            Section(L10n.text("Reçues", "Received")) {
                if follows.receivedRequests.isEmpty {
                    Text(L10n.text("Aucune demande reçue", "No received requests"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(follows.receivedRequests) { item in
                        RequestRow(item: item, direction: .received)
                    }
                }
            }

            Section(L10n.text("Envoyées", "Sent")) {
                if follows.sentRequests.isEmpty {
                    Text(L10n.text("Aucune demande envoyée", "No sent requests"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(follows.sentRequests) { item in
                        RequestRow(item: item, direction: .sent)
                    }
                }
            }
        }
        .navigationTitle(L10n.text("Demandes", "Requests"))
        .refreshable {
            await follows.refresh()
        }
    }
}

private struct RequestRow: View {
    enum Direction {
        case received
        case sent
    }

    @Environment(FollowViewModel.self) private var follows
    let item: FollowRequestItem
    let direction: Direction

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let profile = item.profile {
                NavigationLink {
                    SocialProfileDetailView(profile: profile)
                } label: {
                    SocialProfileRow(profile: profile)
                }
            } else {
                Label(
                    L10n.text("Profil indisponible", "Profile unavailable"),
                    systemImage: "person.crop.circle.badge.questionmark"
                )
            }

            switch direction {
            case .received:
                HStack {
                    Button(L10n.text("Accepter", "Accept")) {
                        Task { await follows.accept(item) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.themeAccent)

                    Button(L10n.text("Refuser", "Decline"), role: .destructive) {
                        Task { await follows.decline(item) }
                    }
                    .buttonStyle(.bordered)
                }
            case .sent:
                Button(L10n.text("Annuler la demande", "Cancel request"), role: .destructive) {
                    Task { await follows.cancel(item) }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}
