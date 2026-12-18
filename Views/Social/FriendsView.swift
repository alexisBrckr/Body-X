import SwiftUI
import PhotosUI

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
                        message: L10n.text("Connecte-toi pour suivre tes amis et partager des statistiques.",
                                           "Sign in to follow your friends and share statistics."),
                        buttonTitle: L10n.text("Se connecter", "Sign in")) { showAuth = true }
                } else if !social.isLoaded {
                    if social.loadFailed {
                        FriendsEmptyState(
                            icon: "wifi.exclamationmark",
                            title: L10n.text("Connexion impossible", "Can't connect"),
                            message: L10n.text("Vérifie ta connexion puis réessaie.", "Check your connection and try again."),
                            buttonTitle: L10n.text("Réessayer", "Try again")) { Task { await social.refresh() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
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
                    message: L10n.text("Ton profil est privé. Tu choisis ce que voient tes abonnés.",
                                       "Your profile is private. You choose what followers see."))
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
                         ? L10n.text("3 à 20 : minuscules, chiffres, _", "3–20: lowercase, digits, _")
                         : L10n.text("Minuscules sans accent, chiffres ou _", "Lowercase without accents, digits or _"))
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
    @State private var showEdit = false

    private enum Segment: Hashable { case following, followers, requests }

    @State private var moderation = ModerationState()

    private var requests: [FollowRelation] { social.followers.filter { $0.status == .pending } }
    private var acceptedFollowers: [FollowRelation] { social.followers.filter { $0.status == .accepted } }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                titleBar

                searchField

                if let error = social.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                        Text(error).font(.footnote)
                        Spacer()
                        Button { social.dismissError() } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                            .buttonStyle(.plain).foregroundColor(.secondary)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                ProfileHeader(profile: social.profile, followers: acceptedFollowers.count,
                              following: social.following.filter { $0.status == .accepted }.count,
                              sharedCount: social.sharing.enabled.count,
                              onEdit: { showEdit = true }, onShare: { showSharing = true })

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

                    if !social.blocked.isEmpty {
                        NavigationLink {
                            BlockedAccountsView()
                        } label: {
                            Text(L10n.text("Comptes bloqués (\(social.blocked.count))", "Blocked accounts (\(social.blocked.count))"))
                                .font(.footnote).foregroundColor(.secondary)
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: searchText) { _, value in Task { await social.search(value) } }
        .refreshable { await social.refresh() }
        .task { await social.requestNotificationAuthorizationIfNeeded() }
        .onAppear { if !requests.isEmpty { segment = .requests } }
        .task {
            // Pas de notification push : on revérifie les demandes toutes les minutes tant que l'écran est ouvert.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                await social.refresh()
                social.dismissError()
            }
        }
        .moderationDialogs($moderation)
        .sheet(isPresented: $showSharing) { SharingSettingsView() }
        .sheet(isPresented: $showEdit) { EditProfileView() }
    }

    /// Titre « Amis » en grand, avec le partage du profil sur la même ligne.
    private var titleBar: some View {
        HStack {
            Text(L10n.text("Amis", "Friends"))
                .font(.system(size: 34, weight: .bold))
            Spacer()
            if let profile = social.profile {
                ShareLink(item: L10n.text("Retrouve-moi sur Body X : @\(profile.username)", "Find me on Body X: @\(profile.username)")) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.themeAccent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(L10n.text("Partager le profil", "Share profile"))
            }
        }
        .padding(.top, 8)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
            TextField(L10n.text("Pseudo ou nom", "Username or name"), text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var followingList: some View {
        if social.following.isEmpty {
            InlineEmpty(icon: "person.badge.plus", text: L10n.text("Aucun abonnement", "No following"))
        }
        ForEach(social.following) { relation in
            let card = PersonCard(profile: relation.profile,
                                  subtitle: relation.status == .pending ? L10n.text("Demande envoyée", "Request sent")
                                      : (social.followsMe(relation.profile.userID) ? L10n.text("Vous vous suivez", "You follow each other") : nil),
                                  stats: relation.status == .accepted ? social.friendStats[relation.profile.userID] : nil,
                                  showStats: relation.status == .accepted) {
                Menu {
                    Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                        Label(relation.status == .pending ? L10n.text("Annuler la demande", "Cancel request")
                                                           : L10n.text("Ne plus suivre", "Unfollow"), systemImage: "person.fill.xmark")
                    }
                    ModerationButtons(profile: relation.profile, state: $moderation)
                } label: { Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 36, height: 36) }
            }
            if relation.status == .accepted {
                NavigationLink {
                    FriendDetailView(profile: relation.profile, stats: social.friendStats[relation.profile.userID])
                } label: { card }
                .buttonStyle(.plain)
            } else {
                card
            }
        }
    }

    @ViewBuilder private var followersList: some View {
        if acceptedFollowers.isEmpty {
            InlineEmpty(icon: "person.2", text: L10n.text("Personne ne te suit pour l'instant.", "Nobody follows you yet."))
        }
        ForEach(acceptedFollowers) { relation in
            PersonCard(profile: relation.profile, subtitle: nil, stats: nil, showStats: false) {
                HStack(spacing: 4) {
                    if social.followStatus(of: relation.profile.userID) == nil {
                        Button { Task { await social.follow(relation.profile) } } label: {
                            Text(L10n.text("Suivre en retour", "Follow back")).font(.footnote.weight(.semibold)).foregroundColor(.white)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Color.themeAccent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Menu {
                        Button(role: .destructive) { Task { await social.remove(relation.profile) } } label: {
                            Label(L10n.text("Retirer cet abonné", "Remove follower"), systemImage: "person.fill.xmark")
                        }
                        ModerationButtons(profile: relation.profile, state: $moderation)
                    } label: { Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 36, height: 36) }
                }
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
                    Menu {
                        ModerationButtons(profile: relation.profile, state: $moderation)
                    } label: { Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 30, height: 36) }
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

// MARK: - Présentation des statistiques

extension StatKey {
    var emoji: String? {
        switch self {
        case .bodyCount: return "🔥"
        case .kissCount: return "😘"
        case .preliCount: return "✨"
        default: return nil
        }
    }

    var symbol: String {
        switch self {
        case .bodyCount: return "flame.fill"
        case .kissCount: return "heart.circle.fill"
        case .preliCount: return "sparkles"
        case .totalCount: return "sum"
        case .peopleCount: return "person.2.fill"
        case .yearCount: return "calendar"
        case .monthCount: return "calendar.badge.clock"
        case .perMonth: return "chart.line.uptrend.xyaxis"
        case .bestMonthCount: return "trophy.fill"
        case .avgRating: return "star.fill"
        case .repeatPeople: return "arrow.triangle.2.circlepath"
        case .meetAgainPct: return "hand.thumbsup.fill"
        case .longestGapDays: return "pause.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .bodyCount: return .themeAccent
        case .kissCount: return .blue
        case .preliCount: return .themePink
        case .avgRating: return .yellow
        case .bestMonthCount: return .orange
        case .repeatPeople, .perMonth: return .green
        default: return .themeAccent
        }
    }

    var title: String {
        switch self {
        case .bodyCount: return "Bodycount"
        case .kissCount: return "Kisscount"
        case .preliCount: return "Prelicount"
        case .totalCount: return L10n.text("Total", "Total")
        case .peopleCount: return L10n.text("Personnes", "People")
        case .yearCount: return L10n.text("Body cette année", "Body this year")
        case .monthCount: return L10n.text("Ce mois-ci", "This month")
        case .perMonth: return L10n.text("Moy. par mois", "Avg. per month")
        case .bestMonthCount: return L10n.text("Meilleur mois", "Best month")
        case .avgRating: return L10n.text("Note moyenne", "Average rating")
        case .repeatPeople: return L10n.text("Personnes revues", "Seen again")
        case .meetAgainPct: return L10n.text("Envie de revoir", "Would meet again")
        case .longestGapDays: return L10n.text("Plus longue pause", "Longest break")
        }
    }

    func formatted(_ value: Double) -> String {
        switch self {
        case .avgRating: return RatingScale.formattedAverage(value) + " / 10"
        case .perMonth: return String(format: "%.1f", value)
        case .meetAgainPct: return "\(Int(value.rounded())) %"
        case .longestGapDays: return "\(Int(value.rounded())) j"
        default: return "\(Int(value.rounded()))"
        }
    }
}

/// Une statistique en tuile : emoji de l'app pour Body, Kiss et Preli, symbole sinon.
private struct StatTile: View {
    let key: StatKey
    let value: Double
    /// Mon chiffre, pour comparer (nil : pas de comparaison).
    var mine: Double? = nil

    var body: some View {
        VStack(spacing: 4) {
            if let emoji = key.emoji {
                Text(emoji).font(.system(size: 18)).frame(height: 20)
            } else {
                Image(systemName: key.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(key.tint)
                    .frame(height: 20)
            }
            Text(key.formatted(value))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(key.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.85)
            if let mine {
                Text(L10n.text("Toi : \(key.formatted(mine))", "You: \(key.formatted(mine))"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.themeAccent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 82)
        .padding(.horizontal, 6).padding(.vertical, 8)
        .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.themeSilver.opacity(0.2), lineWidth: 1))
    }
}

private struct StatTilesGrid: View {
    let stats: SharedStats
    var mine: [StatKey: Double]? = nil

    var body: some View {
        let keys = StatKey.allCases.filter { stats[$0] != nil }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(keys, id: \.self) { key in
                StatTile(key: key, value: stats[key] ?? 0, mine: mine?[key])
            }
        }
    }
}

// MARK: - Avatar

private struct FriendAvatar: View {
    let profile: SocialProfile?
    var size: CGFloat = 46

    var body: some View {
        let parsed = profile?.avatar.flatMap(AvatarCodec.parse)
        AvatarView(
            initials: String((profile?.title ?? "?").replacingOccurrences(of: "@", with: "").prefix(2)).uppercased(),
            gender: nil,
            photoDataBase64: parsed?.photo ?? "",
            customEmoji: parsed?.emoji ?? "",
            customEmojiBackgroundHex: parsed?.colorHex ?? "#C084FC",
            size: size,
            respectsPrivacyMode: false
        )
    }
}

// MARK: - Composants

private struct ProfileHeader: View {
    let profile: SocialProfile?
    let followers: Int
    let following: Int
    let sharedCount: Int
    let onEdit: () -> Void
    let onShare: () -> Void

    private var initials: String {
        String((profile?.title ?? "?").replacingOccurrences(of: "@", with: "").prefix(2)).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 20) {
                ProfilePhotoControl(initials: initials) {
                    LocalAvatar(initials: initials, size: 84)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                                .frame(width: 26, height: 26)
                                .background(Color.themeAccent, in: Circle())
                                .overlay(Circle().stroke(Color.themeBlack, lineWidth: 2))
                        }
                }
                .accessibilityLabel(L10n.text("Modifier la photo de profil", "Edit profile photo"))

                counter(followers, L10n.text("abonnés", "followers"))
                counter(following, L10n.text("abonnements", "following"))
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile?.title ?? "").font(.title3.weight(.bold))
                    if let profile, !profile.displayName.isEmpty {
                        Text("@" + profile.username).font(.subheadline).foregroundColor(.secondary)
                    }
                }
                Spacer()
                Button(action: onEdit) {
                    Text(L10n.text("Modifier", "Edit"))
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Color.themeSurface, in: Capsule())
                        .foregroundColor(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("Modifier le profil", "Edit profile"))
            }

            Button(action: onShare) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.themeAccent)
                    Text(L10n.text("Statistiques partagées", "Shared statistics"))
                        .font(.footnote.weight(.medium))
                    Text("·").foregroundColor(.secondary)
                    Text(sharedCount == 0 ? L10n.text("aucune", "none")
                                          : L10n.text("\(sharedCount) activée\(sharedCount > 1 ? "s" : "")", "\(sharedCount) on"))
                        .font(.footnote)
                        .foregroundColor(sharedCount == 0 ? .secondary : .themeAccent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.themeSilver.opacity(0.25), lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

private struct PersonCard<Trailing: View>: View {
    let profile: SocialProfile
    let subtitle: String?
    let stats: SharedStats?
    let showStats: Bool
    @ViewBuilder var trailing: () -> Trailing

    /// Aperçu : les trois premières statistiques partagées.
    private var previewKeys: [StatKey] {
        guard let stats else { return [] }
        return Array(StatKey.allCases.filter { stats[$0] != nil }.prefix(3))
    }

    var body: some View {
        HStack(spacing: 12) {
            FriendAvatar(profile: profile)
            VStack(alignment: .leading, spacing: 5) {
                Text(profile.title).font(.body.weight(.semibold))
                if let subtitle { Text(subtitle).font(.footnote).foregroundColor(.secondary) }
                else if !profile.displayName.isEmpty { Text("@" + profile.username).font(.footnote).foregroundColor(.secondary) }
                if showStats {
                    if previewKeys.isEmpty {
                        Text(L10n.text("Aucune statistique partagée", "No shared statistics"))
                            .font(.caption).foregroundColor(.secondary)
                    } else if let stats {
                        HStack(spacing: 6) {
                            ForEach(previewKeys, id: \.self) { key in
                                HStack(spacing: 3) {
                                    if let emoji = key.emoji { Text(emoji) }
                                    else { Image(systemName: key.symbol).foregroundColor(key.tint) }
                                    Text(key.formatted(stats[key] ?? 0)).fontWeight(.semibold)
                                }
                                .font(.caption)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(key.tint.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(12)
        .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Fiche d'un ami : toutes les statistiques qu'il partage avec toi, comparées aux tiennes.
private struct FriendDetailView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile
    let stats: SharedStats?
    @State private var showUnfollow = false
    @State private var moderation = ModerationState()

    private var updatedText: String? {
        guard let date = stats?.updatedAt else { return nil }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.unitsStyle = .short
        return L10n.text("Mis à jour \(formatter.localizedString(for: date, relativeTo: Date()))",
                         "Updated \(formatter.localizedString(for: date, relativeTo: Date()))")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FriendAvatar(profile: profile, size: 96).padding(.top, 8)
                VStack(spacing: 2) {
                    Text(profile.title).font(.title2.weight(.bold))
                    Text("@" + profile.username).font(.subheadline).foregroundColor(.secondary)
                    if social.followsMe(profile.userID) {
                        Text(L10n.text("Vous vous suivez", "You follow each other"))
                            .font(.caption.weight(.semibold)).foregroundColor(.themeAccent).padding(.top, 4)
                    }
                }
                if let stats, !stats.isEmpty {
                    StatTilesGrid(stats: stats, mine: social.currentValues())
                    if let updatedText {
                        Text(updatedText).font(.caption).foregroundColor(.secondary)
                    }
                } else {
                    InlineEmpty(icon: "eye.slash", text: L10n.text("Aucune statistique partagée", "No shared statistics"))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background(Color.themeBlack.ignoresSafeArea())
        .navigationTitle(profile.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { showUnfollow = true } label: {
                        Label(L10n.text("Ne plus suivre", "Unfollow"), systemImage: "person.fill.xmark")
                    }
                    ModerationButtons(profile: profile, state: $moderation)
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .moderationDialogs($moderation, onBlocked: { dismiss() })
        .confirmationDialog(L10n.text("Ne plus suivre \(profile.title) ?", "Unfollow \(profile.title)?"),
                            isPresented: $showUnfollow, titleVisibility: .visible) {
            Button(L10n.text("Ne plus suivre", "Unfollow"), role: .destructive) {
                Task { await social.remove(profile); dismiss() }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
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
        } else if social.isSearching && social.results.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 36)
        } else if social.searchFailed {
            InlineEmpty(icon: "wifi.exclamationmark", text: L10n.text("Recherche impossible. Réessaie.", "Search failed. Try again."))
        } else if social.results.isEmpty {
            InlineEmpty(icon: "person.fill.questionmark", text: L10n.text("Aucun profil trouvé.", "No profile found."))
        }
        ForEach(social.results) { profile in
            let status = social.followStatus(of: profile.userID)
            let followsMe = social.followsMe(profile.userID)
            PersonCard(profile: profile,
                       subtitle: "@\(profile.username)" + (followsMe ? " · " + L10n.text("Te suit", "Follows you") : ""),
                       stats: nil, showStats: false) {
                switch status {
                case .pending:
                    resultTag(L10n.text("Demandé", "Requested"), filled: false)
                case .accepted:
                    resultTag(L10n.text("Abonné", "Following"), filled: false)
                case nil:
                    Button { Task { await social.follow(profile) } } label: {
                        resultTag(followsMe ? L10n.text("Suivre en retour", "Follow back") : L10n.text("Suivre", "Follow"), filled: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func resultTag(_ title: String, filled: Bool) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(filled ? .white : .secondary)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(filled ? Color.themeAccent : Color.secondary.opacity(0.16), in: Capsule())
    }
}

// MARK: - Modifier le profil

/// Ma photo, telle qu'elle est dans Profil (mêmes réglages : une seule photo pour toute l'app).
private struct LocalAvatar: View {
    let initials: String
    var size: CGFloat
    @AppStorage("profile.imageBase64") private var imageBase64: String = ""
    @AppStorage("profile.customEmoji") private var customEmoji: String = ""
    @AppStorage("profile.customEmojiBgHex") private var customEmojiBgHex: String = "#C084FC"

    var body: some View {
        AvatarView(initials: initials, gender: nil, photoDataBase64: imageBase64,
                   customEmoji: customEmoji, customEmojiBackgroundHex: customEmojiBgHex,
                   size: size, respectsPrivacyMode: false)
    }
}

private struct EditProfileView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""

    private var initials: String {
        String((social.profile?.title ?? "?").replacingOccurrences(of: "@", with: "").prefix(2)).uppercased()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        ProfilePhotoControl(initials: initials) {
                            LocalAvatar(initials: initials, size: 110)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField(L10n.text("Nom affiché", "Display name"), text: $displayName)
                }
                if let error = social.errorMessage {
                    Section { Text(error).font(.footnote).foregroundColor(.red) }
                }
            }
            .navigationTitle(L10n.text("Modifier le profil", "Edit profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("Annuler", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("Enregistrer", "Save")) {
                        Task {
                            await social.updateDisplayName(displayName)
                            if social.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(social.isBusy)
                }
            }
            .onAppear { displayName = social.profile?.displayName ?? "" }
        }
        .tint(.themeAccent)
    }
}

// MARK: - Statistiques partagées

private struct SharingSettingsView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss

    private let groups: [(title: String, keys: [StatKey])] = [
        (L10n.text("Compteurs", "Counters"), [.bodyCount, .kissCount, .preliCount, .totalCount, .peopleCount]),
        (L10n.text("Rythme", "Pace"), [.yearCount, .monthCount, .perMonth, .bestMonthCount]),
        (L10n.text("Qualité et fidélité", "Quality and loyalty"), [.avgRating, .repeatPeople, .meetAgainPct, .longestGapDays])
    ]

    private var preview: SharedStats {
        SharedStats(values: social.currentValues().filter { social.sharing.enabled.contains($0.key) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if preview.isEmpty {
                        Label(L10n.text("Rien n'est partagé", "Nothing is shared"),
                              systemImage: "eye.slash")
                            .font(.subheadline).foregroundColor(.secondary)
                    } else {
                        StatTilesGrid(stats: preview)
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    }
                } header: {
                    Text(L10n.text("Ce que voient tes abonnés", "What your followers see"))
                } footer: {
                    Text(L10n.text("Visible uniquement par tes abonnés acceptés.", "Only visible to followers you accepted."))
                }

                ForEach(groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.keys, id: \.self) { key in
                            Toggle(isOn: Binding(get: { social.sharing.enabled.contains(key) },
                                                 set: { social.setSharing(key, $0) })) {
                                HStack(spacing: 8) {
                                    if let emoji = key.emoji { Text(emoji).frame(width: 22) }
                                    else { Image(systemName: key.symbol).foregroundColor(key.tint).frame(width: 22) }
                                    Text(key.title)
                                }
                            }
                        }
                    }
                }

                Section {
                    Button(L10n.text("Tout activer", "Enable all")) { social.setAllSharing(true) }
                    Button(L10n.text("Tout désactiver", "Disable all"), role: .destructive) { social.setAllSharing(false) }
                }
            }
            .navigationTitle(L10n.text("Statistiques partagées", "Shared statistics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("OK", "Done")) { dismiss() } } }
        }
        .tint(.themeAccent)
    }
}
