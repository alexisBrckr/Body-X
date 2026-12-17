import SwiftUI

/// Onglet « Amis » : profil privé, abonnements avec demande à accepter. Seules les statistiques
/// que tu choisis de partager sont visibles, uniquement par les abonnés que tu as acceptés.
struct FriendsTabView: View {
    @EnvironmentObject private var session: SessionCoordinator
    @EnvironmentObject private var social: SocialCoordinator
    @State private var showAuth = false

    var body: some View {
        NavigationStack {
            Group {
                if session.state.account == nil {
                    FriendsEmptyState(
                        icon: "person.2.fill",
                        title: L10n.text("Retrouve tes amis", "Find your friends"),
                        message: L10n.text("Connecte-toi pour suivre tes amis et partager, si tu veux, quelques statistiques. Tes rencontres ne sont jamais partagées.",
                                           "Sign in to follow your friends and, if you want, share a few statistics. Your encounters are never shared."),
                        buttonTitle: L10n.text("Se connecter", "Sign in")) { showAuth = true }
                } else if !social.isLoaded {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if social.profile == nil {
                    CreateProfileView()
                } else {
                    FriendsHome()
                }
            }
            .background(Color.themeBlack.ignoresSafeArea())
            .navigationTitle(L10n.text("Amis", "Friends"))
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showAuth) { AccountAuthSheet() }
            .task(id: session.state.account?.uid) { await social.refresh() }
        }
    }
}

// MARK: - Etats vides et création de profil

private struct FriendsEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 76, height: 76)
                .background(LinearGradient(colors: [.themeAccent, .themePink], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(title).font(.title2.weight(.bold))
            Text(message).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundColor(.white)
                        .background(LinearGradient(colors: [.themeAccent, .themePink], startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
        .padding(28)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CreateProfileView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @State private var username = ""
    @State private var displayName = ""

    private var cleaned: String { SocialCoordinator.normalizedUsername(username) }
    private var isValid: Bool { SocialCoordinator.isValidUsername(cleaned) }
    private var canCreate: Bool { isValid && !social.isBusy }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                FriendsEmptyState(
                    icon: "person.crop.circle.badge.plus",
                    title: L10n.text("Crée ton profil", "Create your profile"),
                    message: L10n.text("Ton profil est privé : on ne voit que ton pseudo, et toi seul décides des statistiques partagées avec les abonnés que tu acceptes.",
                                       "Your profile is private: only your username is visible, and you alone decide which statistics are shared with followers you accept."))
                    .frame(height: 250)
                VStack(spacing: 12) {
                    card {
                        HStack {
                            Text("@").foregroundColor(.secondary)
                            TextField(L10n.text("pseudo", "username"), text: $username)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                    }
                    Text(username.isEmpty || isValid
                         ? L10n.text("3 à 20 caractères : minuscules, chiffres et _.", "3–20 characters: lowercase letters, digits and _.")
                         : L10n.text("Format invalide : utilise seulement des minuscules sans accent, des chiffres ou _.",
                                     "Invalid format: use only lowercase letters without accents, digits or _."))
                        .font(.footnote)
                        .foregroundColor(username.isEmpty || isValid ? .secondary : .red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    card { TextField(L10n.text("Nom affiché (facultatif)", "Display name (optional)"), text: $displayName) }
                    if let error = social.errorMessage {
                        Text(error).font(.footnote).foregroundColor(.red).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button {
                        Task { await social.createProfile(username: username, displayName: displayName) }
                    } label: {
                        Group { if social.isBusy { ProgressView().tint(.white) } else { Text(L10n.text("Créer mon profil", "Create my profile")).font(.headline) } }
                            .frame(maxWidth: .infinity, minHeight: 50).foregroundColor(.white)
                            .background(LinearGradient(colors: [.themeAccent, .themePink], startPoint: .leading, endPoint: .trailing),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .opacity(canCreate ? 1 : 0.45)
                    }
                    .buttonStyle(.plain).disabled(!canCreate)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 480)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(.horizontal, 16).frame(height: 52)
            .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Accueil des amis

private struct FriendsHome: View {
    @EnvironmentObject private var social: SocialCoordinator
    @State private var segment: Segment = .following
    @State private var searchText = ""
    @State private var showSharing = false

    private enum Segment: Hashable { case following, followers, requests }

    private var requests: [FollowRelation] { social.followers.filter { $0.status == .pending } }
    private var acceptedFollowers: [FollowRelation] { social.followers.filter { $0.status == .accepted } }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                ProfileHeader(profile: social.profile, followers: acceptedFollowers.count,
                              following: social.following.filter { $0.status == .accepted }.count)

                if searchText.trimmingCharacters(in: .whitespaces).count >= 1 {
                    SearchResults(text: searchText)
                } else {
                    Picker("", selection: $segment) {
                        Text(L10n.text("Abonnements", "Following")).tag(Segment.following)
                        Text(L10n.text("Abonnés", "Followers")).tag(Segment.followers)
                        Text(requests.isEmpty ? L10n.text("Demandes", "Requests")
                                              : L10n.text("Demandes (\(requests.count))", "Requests (\(requests.count))")).tag(Segment.requests)
                    }
                    .pickerStyle(.segmented)

                    switch segment {
                    case .following: followingList
                    case .followers: followersList
                    case .requests: requestsList
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: L10n.text("Chercher un pseudo", "Search a username"))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: searchText) { _, value in Task { await social.search(value) } }
        .refreshable { await social.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSharing = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel(L10n.text("Statistiques partagées", "Shared statistics"))
            }
        }
        .sheet(isPresented: $showSharing) { SharingSettingsView() }
    }

    @ViewBuilder private var followingList: some View {
        if social.following.isEmpty {
            InlineEmpty(icon: "magnifyingglass", text: L10n.text("Tu ne suis personne. Cherche un pseudo avec la barre de recherche.",
                                                                "You follow nobody. Use the search bar to find a username."))
        }
        ForEach(social.following) { relation in
            PersonCard(profile: relation.profile,
                       subtitle: relation.status == .pending ? L10n.text("Demande envoyée", "Request sent") : nil,
                       stats: relation.status == .accepted ? social.friendStats[relation.profile.userID] : nil,
                       showStats: relation.status == .accepted) {
                Menu {
                    Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                        Label(relation.status == .pending ? L10n.text("Annuler la demande", "Cancel request")
                                                           : L10n.text("Ne plus suivre", "Unfollow"), systemImage: "person.fill.xmark")
                    }
                } label: { Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 36, height: 36) }
            }
        }
    }

    @ViewBuilder private var followersList: some View {
        if acceptedFollowers.isEmpty {
            InlineEmpty(icon: "person.2", text: L10n.text("Personne ne te suit pour l'instant.", "Nobody follows you yet."))
        }
        ForEach(acceptedFollowers) { relation in
            PersonCard(profile: relation.profile, subtitle: nil, stats: nil, showStats: false) {
                Menu {
                    Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                        Label(L10n.text("Retirer cet abonné", "Remove follower"), systemImage: "person.fill.xmark")
                    }
                } label: { Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 36, height: 36) }
            }
        }
    }

    @ViewBuilder private var requestsList: some View {
        if requests.isEmpty {
            InlineEmpty(icon: "tray", text: L10n.text("Aucune demande en attente.", "No pending requests."))
        }
        ForEach(requests) { relation in
            PersonCard(profile: relation.profile, subtitle: L10n.text("Veut te suivre", "Wants to follow you"),
                       stats: nil, showStats: false) {
                HStack(spacing: 8) {
                    Button { Task { await social.remove(relation.profile) } } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.bold)).frame(width: 36, height: 36)
                            .background(Color.secondary.opacity(0.18), in: Circle())
                    }
                    Button { Task { await social.accept(relation.profile) } } label: {
                        Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundColor(.white)
                            .frame(width: 36, height: 36).background(Color.themeAccent, in: Circle())
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Composants

private struct ProfileHeader: View {
    let profile: SocialProfile?
    let followers: Int
    let following: Int

    var body: some View {
        VStack(spacing: 12) {
            FriendAvatar(name: profile?.title ?? "?", size: 84)
            VStack(spacing: 2) {
                Text(profile?.title ?? "").font(.title3.weight(.bold))
                if let profile, !profile.displayName.isEmpty {
                    Text("@" + profile.username).font(.subheadline).foregroundColor(.secondary)
                }
            }
            HStack(spacing: 0) {
                counter(followers, L10n.text("abonnés", "followers"))
                Divider().frame(height: 28)
                counter(following, L10n.text("abonnements", "following"))
            }
            .padding(.vertical, 10)
            .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.top, 4)
    }

    private func counter(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title3.weight(.bold).monospacedDigit())
            Text(label).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FriendAvatar: View {
    let name: String
    var size: CGFloat = 46

    var body: some View {
        Text(String(name.replacingOccurrences(of: "@", with: "").prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [.themeAccent, .themePink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
    }
}

private struct PersonCard<Trailing: View>: View {
    let profile: SocialProfile
    let subtitle: String?
    let stats: SharedStats?
    let showStats: Bool
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            FriendAvatar(name: profile.title)
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.title).font(.body.weight(.semibold))
                if let subtitle { Text(subtitle).font(.footnote).foregroundColor(.secondary) }
                else if !profile.displayName.isEmpty { Text("@" + profile.username).font(.footnote).foregroundColor(.secondary) }
                if showStats { StatChips(stats: stats) }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(12)
        .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct StatChips: View {
    let stats: SharedStats?

    var body: some View {
        let chips: [String] = [
            stats?.bodyCount.map { "🔥 \($0)" },
            stats?.kissCount.map { "😘 \($0)" },
            stats?.preliCount.map { "✨ \($0)" },
            stats?.yearCount.map { L10n.text("\($0) cette année", "\($0) this year") },
            stats?.avgRating.map { String(format: "★ %.1f", $0) }
        ].compactMap { $0 }
        if chips.isEmpty {
            Text(L10n.text("Aucune statistique partagée", "No shared statistics"))
                .font(.caption).foregroundColor(.secondary)
        } else {
            HStack(spacing: 6) {
                ForEach(chips, id: \.self) { chip in
                    Text(chip).font(.caption.weight(.medium))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.themeAccent.opacity(0.16), in: Capsule())
                }
            }
        }
    }
}

private struct InlineEmpty: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.title).foregroundColor(.secondary)
            Text(text).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
    }
}

private struct SearchResults: View {
    @EnvironmentObject private var social: SocialCoordinator
    let text: String

    var body: some View {
        if text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "").count < 3 {
            InlineEmpty(icon: "keyboard", text: L10n.text("Tape au moins 3 caractères.", "Type at least 3 characters."))
        } else if social.results.isEmpty {
            InlineEmpty(icon: "person.fill.questionmark", text: L10n.text("Aucun profil trouvé.", "No profile found."))
        }
        ForEach(social.results) { profile in
            let existing = social.following.first { $0.profile.userID == profile.userID }
            PersonCard(profile: profile, subtitle: nil, stats: nil, showStats: false) {
                if let existing {
                    Text(existing.status == .pending ? L10n.text("Demandé", "Requested") : L10n.text("Abonné", "Following"))
                        .font(.footnote.weight(.medium)).foregroundColor(.secondary)
                } else {
                    Button { Task { await social.follow(profile) } } label: {
                        Text(L10n.text("Suivre", "Follow")).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(Color.themeAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct SharingSettingsView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(L10n.text("Nombre de Bodycount", "Bodycount number"), isOn: $social.sharing.body)
                    Toggle(L10n.text("Nombre de Kisscount", "Kisscount number"), isOn: $social.sharing.kiss)
                    Toggle(L10n.text("Nombre de Prelicount", "Prelicount number"), isOn: $social.sharing.preli)
                    Toggle(L10n.text("Bodycount de l'année", "This year's Bodycount"), isOn: $social.sharing.year)
                    Toggle(L10n.text("Note moyenne", "Average rating"), isOn: $social.sharing.rating)
                } footer: {
                    Text(L10n.text("Tout est désactivé par défaut. Seuls tes abonnés acceptés voient ces chiffres, jamais le détail de tes rencontres.",
                                   "Everything is off by default. Only accepted followers see these numbers, never your encounter details."))
                }
            }
            .navigationTitle(L10n.text("Statistiques partagées", "Shared statistics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("OK", "Done")) { dismiss() } } }
        }
        .tint(.themeAccent)
    }
}
