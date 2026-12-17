import SwiftUI

/// Amis : abonnements façon Instagram, profil privé. Seules les statistiques que tu choisis
/// de partager sont visibles, uniquement par les abonnés que tu as acceptés.
struct FriendsView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @State private var searchText = ""
    @State private var username = ""
    @State private var displayName = ""

    var body: some View {
        List {
            if let error = social.errorMessage {
                Section { Text(error).font(.footnote).foregroundColor(.red) }
            }
            if !social.isLoaded {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            } else if social.profile == nil {
                createProfileSection
            } else {
                profileSection
                requestsSection
                if !searchText.isEmpty { searchSection }
                followingSection
                followersSection
                sharingSection
            }
        }
        .navigationTitle(L10n.text("Amis", "Friends"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: L10n.text("Chercher un pseudo", "Search a username"))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: searchText) { _, value in Task { await social.search(value) } }
        .refreshable { await social.refresh() }
        .task { await social.refresh() }
    }

    // MARK: Sections

    private var createProfileSection: some View {
        Section {
            TextField(L10n.text("Pseudo (ex. alex_92)", "Username (e.g. alex_92)"), text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField(L10n.text("Nom affiché (facultatif)", "Display name (optional)"), text: $displayName)
            Button {
                Task { await social.createProfile(username: username, displayName: displayName) }
            } label: {
                Text(L10n.text("Créer mon profil", "Create my profile"))
            }
            .disabled(username.trimmingCharacters(in: .whitespaces).count < 3 || social.isBusy)
        } header: {
            Text(L10n.text("Ton profil", "Your profile"))
        } footer: {
            Text(L10n.text(
                "Ton profil est privé : on ne voit que ton pseudo, et seules les personnes que tu acceptes voient les statistiques que tu choisis de partager. Tes rencontres ne sont jamais partagées.",
                "Your profile is private: only your username is visible, and only people you accept see the statistics you choose to share. Your encounters are never shared."))
        }
    }

    private var profileSection: some View {
        Section {
            Label(social.profile?.title ?? "", systemImage: "person.crop.circle")
            if let profile = social.profile, !profile.displayName.isEmpty {
                Text("@" + profile.username).font(.footnote).foregroundColor(.secondary)
            }
        } header: { Text(L10n.text("Mon profil", "My profile")) }
    }

    @ViewBuilder private var requestsSection: some View {
        let pending = social.followers.filter { $0.status == .pending }
        if !pending.isEmpty {
            Section {
                ForEach(pending) { relation in
                    HStack {
                        Text(relation.profile.title)
                        Spacer()
                        Button(L10n.text("Refuser", "Decline")) { Task { await social.remove(relation.profile) } }
                            .buttonStyle(.bordered)
                        Button(L10n.text("Accepter", "Accept")) { Task { await social.accept(relation.profile) } }
                            .buttonStyle(.borderedProminent).tint(.themeAccent)
                    }
                    .buttonStyle(.borderless)
                }
            } header: { Text(L10n.text("Demandes d'abonnement", "Follow requests")) }
        }
    }

    private var searchSection: some View {
        Section {
            if social.results.isEmpty {
                Text(searchText.count < 3 ? L10n.text("Tape au moins 3 caractères.", "Type at least 3 characters.")
                                          : L10n.text("Aucun résultat.", "No results."))
                    .foregroundColor(.secondary)
            }
            ForEach(social.results) { profile in
                let existing = social.following.first { $0.profile.userID == profile.userID }
                HStack {
                    VStack(alignment: .leading) {
                        Text(profile.title)
                        if !profile.displayName.isEmpty { Text("@" + profile.username).font(.footnote).foregroundColor(.secondary) }
                    }
                    Spacer()
                    if let existing {
                        Text(existing.status == .pending ? L10n.text("Demandé", "Requested") : L10n.text("Abonné", "Following"))
                            .font(.footnote).foregroundColor(.secondary)
                    } else {
                        Button(L10n.text("Suivre", "Follow")) { Task { await social.follow(profile) } }
                            .buttonStyle(.borderedProminent).tint(.themeAccent)
                    }
                }
                .buttonStyle(.borderless)
            }
        } header: { Text(L10n.text("Résultats", "Results")) }
    }

    private var followingSection: some View {
        Section {
            if social.following.isEmpty {
                Text(L10n.text("Tu ne suis personne. Cherche un pseudo ci-dessus.", "You follow nobody. Search a username above."))
                    .foregroundColor(.secondary).font(.footnote)
            }
            ForEach(social.following) { relation in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(relation.profile.title)
                        Spacer()
                        if relation.status == .pending {
                            Text(L10n.text("En attente", "Pending")).font(.footnote).foregroundColor(.secondary)
                        }
                    }
                    if relation.status == .accepted {
                        StatsLine(stats: social.friendStats[relation.profile.userID])
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                        Text(relation.status == .pending ? L10n.text("Annuler", "Cancel") : L10n.text("Ne plus suivre", "Unfollow"))
                    }
                }
            }
        } header: { Text(L10n.text("Abonnements", "Following")) }
    }

    @ViewBuilder private var followersSection: some View {
        let accepted = social.followers.filter { $0.status == .accepted }
        Section {
            if accepted.isEmpty {
                Text(L10n.text("Personne ne te suit pour l'instant.", "Nobody follows you yet."))
                    .foregroundColor(.secondary).font(.footnote)
            }
            ForEach(accepted) { relation in
                Text(relation.profile.title)
                    .swipeActions {
                        Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                            Text(L10n.text("Retirer", "Remove"))
                        }
                    }
            }
        } header: { Text(L10n.text("Abonnés", "Followers")) }
    }

    private var sharingSection: some View {
        Section {
            Toggle(L10n.text("Nombre de Bodycount", "Bodycount number"), isOn: $social.sharing.body)
            Toggle(L10n.text("Nombre de Kisscount", "Kisscount number"), isOn: $social.sharing.kiss)
            Toggle(L10n.text("Nombre de Prelicount", "Prelicount number"), isOn: $social.sharing.preli)
            Toggle(L10n.text("Bodycount de l'année", "This year's Bodycount"), isOn: $social.sharing.year)
            Toggle(L10n.text("Note moyenne", "Average rating"), isOn: $social.sharing.rating)
        } header: {
            Text(L10n.text("Statistiques partagées", "Shared statistics"))
        } footer: {
            Text(L10n.text("Tout est désactivé par défaut. Seuls tes abonnés acceptés voient ces chiffres, jamais le détail de tes rencontres.",
                           "Everything is off by default. Only accepted followers see these numbers, never your encounter details."))
        }
    }
}

private struct StatsLine: View {
    let stats: SharedStats?

    var body: some View {
        let parts: [String] = [
            stats?.bodyCount.map { "🔥 \($0)" },
            stats?.kissCount.map { "😘 \($0)" },
            stats?.preliCount.map { "✨ \($0)" },
            stats?.yearCount.map { L10n.text("\($0) cette année", "\($0) this year") },
            stats?.avgRating.map { String(format: "★ %.1f", $0) }
        ].compactMap { $0 }
        Text(parts.isEmpty ? L10n.text("Aucune statistique partagée", "No shared statistics") : parts.joined(separator: "  ·  "))
            .font(.footnote).foregroundColor(.secondary)
    }
}
