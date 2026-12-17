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
    @State private var showEdit = false

    private enum Segment: Hashable { case following, followers, requests }

    private var requests: [FollowRelation] { social.followers.filter { $0.status == .pending } }
    private var acceptedFollowers: [FollowRelation] { social.followers.filter { $0.status == .accepted } }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                ProfileHeader(profile: social.profile, followers: acceptedFollowers.count,
                              following: social.following.filter { $0.status == .accepted }.count,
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
        .sheet(isPresented: $showSharing) { SharingSettingsView() }
        .sheet(isPresented: $showEdit) { EditProfileView() }
    }

    @ViewBuilder private var followingList: some View {
        if social.following.isEmpty {
            InlineEmpty(icon: "magnifyingglass", text: L10n.text("Tu ne suis personne. Cherche un pseudo avec la barre de recherche.",
                                                                "You follow nobody. Use the search bar to find a username."))
        }
        ForEach(social.following) { relation in
            NavigationLink {
                FriendDetailView(profile: relation.profile, stats: social.friendStats[relation.profile.userID])
            } label: {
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
            .buttonStyle(.plain)
            .disabled(relation.status != .accepted)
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

    var explanation: String {
        switch self {
        case .bodyCount, .kissCount, .preliCount: return L10n.text("Le nombre total de ce compteur", "The total of this counter")
        case .totalCount: return L10n.text("Toutes catégories confondues", "All categories combined")
        case .peopleCount: return L10n.text("Le nombre de personnes différentes", "The number of different people")
        case .yearCount: return L10n.text("Bodycount de l'année en cours", "Bodycount for the current year")
        case .monthCount: return L10n.text("Rencontres du mois en cours", "Encounters this month")
        case .perMonth: return L10n.text("Rythme moyen depuis le début", "Average pace since the beginning")
        case .bestMonthCount: return L10n.text("Le record sur un mois, sans la date", "Your monthly record, without the date")
        case .avgRating: return L10n.text("Moyenne de tes notes Body", "Average of your Body ratings")
        case .repeatPeople: return L10n.text("Revues au moins deux fois", "Seen at least twice")
        case .meetAgainPct: return L10n.text("Part des rencontres que tu reverrais", "Share of encounters you would see again")
        case .longestGapDays: return L10n.text("Le plus grand écart, en jours", "Longest gap, in days")
        }
    }

    func formatted(_ value: Double) -> String {
        switch self {
        case .avgRating, .perMonth: return String(format: "%.1f", value)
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
        }
        .frame(maxWidth: .infinity, minHeight: 82)
        .padding(.horizontal, 6).padding(.vertical, 8)
        .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.themeSilver.opacity(0.2), lineWidth: 1))
    }
}

private struct StatTilesGrid: View {
    let stats: SharedStats

    var body: some View {
        let keys = StatKey.allCases.filter { stats[$0] != nil }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(keys, id: \.self) { key in
                StatTile(key: key, value: stats[key] ?? 0)
            }
        }
    }
}

// MARK: - Avatar

private enum AvatarCache {
    static let cache = NSCache<NSString, UIImage>()

    static func image(for base64: String) -> UIImage? {
        let key = NSString(string: String(base64.hashValue))
        if let cached = cache.object(forKey: key) { return cached }
        guard let data = Data(base64Encoded: base64), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Recadre au carré, réduit à 256 px et compresse pour rester sous la limite du serveur.
    static func prepare(_ data: Data) -> Data? {
        guard let source = UIImage(data: data) else { return nil }
        let side = min(source.size.width, source.size.height)
        guard side > 0 else { return nil }
        let crop = CGRect(x: (source.size.width - side) / 2, y: (source.size.height - side) / 2, width: side, height: side)
        let target = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            let scale = target.width / side
            source.draw(in: CGRect(x: -crop.origin.x * scale, y: -crop.origin.y * scale,
                                   width: source.size.width * scale, height: source.size.height * scale))
        }
        for quality in stride(from: 0.8, through: 0.3, by: -0.1) {
            if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count * 4 / 3 < 55_000 { return jpeg }
        }
        return nil
    }
}

private struct FriendAvatar: View {
    let profile: SocialProfile?
    var size: CGFloat = 46

    var body: some View {
        Group {
            if let avatar = profile?.avatar, let image = AvatarCache.image(for: avatar) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(String((profile?.title ?? "?").replacingOccurrences(of: "@", with: "").prefix(1)).uppercased())
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [.themeAccent, .themePink], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

// MARK: - Composants

private struct ProfileHeader: View {
    let profile: SocialProfile?
    let followers: Int
    let following: Int
    let onEdit: () -> Void
    let onShare: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Button(action: onEdit) {
                FriendAvatar(profile: profile, size: 96)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.themeAccent, in: Circle())
                            .overlay(Circle().stroke(Color.themeBlack, lineWidth: 2))
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("Modifier la photo de profil", "Edit profile photo"))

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

            HStack(spacing: 10) {
                headerButton("pencil", L10n.text("Modifier le profil", "Edit profile"), action: onEdit)
                headerButton("slider.horizontal.3", L10n.text("Stats partagées", "Shared stats"), action: onShare)
            }
        }
        .padding(.top, 4)
    }

    private func headerButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.themeAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundColor(.themeAccent)
        }
        .buttonStyle(.plain)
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

/// Fiche d'un ami : toutes les statistiques qu'il partage avec toi.
private struct FriendDetailView: View {
    let profile: SocialProfile
    let stats: SharedStats?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                FriendAvatar(profile: profile, size: 96).padding(.top, 8)
                VStack(spacing: 2) {
                    Text(profile.title).font(.title2.weight(.bold))
                    Text("@" + profile.username).font(.subheadline).foregroundColor(.secondary)
                }
                if let stats, !stats.isEmpty {
                    StatTilesGrid(stats: stats)
                } else {
                    InlineEmpty(icon: "eye.slash",
                                text: L10n.text("\(profile.title) ne partage aucune statistique avec toi pour l'instant.",
                                                "\(profile.title) isn't sharing any statistics with you yet."))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background(Color.themeBlack.ignoresSafeArea())
        .navigationTitle(profile.title)
        .navigationBarTitleDisplayMode(.inline)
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

// MARK: - Modifier le profil

private struct EditProfileView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var displayName = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var newAvatar: Data?
    @State private var removeAvatar = false
    @State private var photoError = false

    private var previewProfile: SocialProfile? {
        guard let current = social.profile else { return nil }
        var preview = SocialProfile(userID: current.userID, username: current.username, displayName: displayName)
        if removeAvatar { preview.avatar = nil }
        else if let newAvatar { preview.avatar = newAvatar.base64EncodedString() }
        else { preview.avatar = current.avatar }
        return preview
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        FriendAvatar(profile: previewProfile, size: 110)
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Text(L10n.text("Choisir une photo", "Choose a photo")).font(.subheadline.weight(.semibold))
                        }
                        if previewProfile?.avatar != nil {
                            Button(role: .destructive) { newAvatar = nil; removeAvatar = true; pickerItem = nil } label: {
                                Text(L10n.text("Retirer la photo", "Remove photo")).font(.subheadline)
                            }
                        }
                        if photoError {
                            Text(L10n.text("Cette image n'a pas pu être utilisée.", "This image couldn't be used."))
                                .font(.footnote).foregroundColor(.red)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField(L10n.text("Nom affiché", "Display name"), text: $displayName)
                } footer: {
                    Text(L10n.text("Ta photo et ton nom sont visibles par les personnes avec qui tu as une demande ou un abonnement. Ton pseudo @\(social.profile?.username ?? "") ne change pas.",
                                   "Your photo and name are visible to people you have a request or follow with. Your @\(social.profile?.username ?? "") username doesn't change."))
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
                    Button(L10n.text("Enregistrer", "Save")) { save() }.disabled(social.isBusy)
                }
            }
            .onAppear { displayName = social.profile?.displayName ?? "" }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    photoError = false
                    if let data = try? await item.loadTransferable(type: Data.self), let prepared = AvatarCache.prepare(data) {
                        newAvatar = prepared; removeAvatar = false
                    } else { photoError = true }
                }
            }
        }
        .tint(.themeAccent)
    }

    private func save() {
        let current = social.profile?.avatar.flatMap { Data(base64Encoded: $0) }
        let avatar: Data? = removeAvatar ? nil : (newAvatar ?? current)
        Task {
            await social.updateProfile(displayName: displayName, avatarJPEG: avatar)
            if social.errorMessage == nil { dismiss() }
        }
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
                        Label(L10n.text("Rien n'est partagé : tes abonnés ne voient aucun chiffre.", "Nothing is shared: followers see no numbers."),
                              systemImage: "eye.slash")
                            .font(.subheadline).foregroundColor(.secondary)
                    } else {
                        StatTilesGrid(stats: preview)
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    }
                } header: {
                    Text(L10n.text("Ce que voient tes abonnés", "What your followers see"))
                } footer: {
                    Text(L10n.text("Seuls les abonnés que tu as acceptés voient ces chiffres. Jamais de lieu, de prénom, de date ni de détail de rencontre.",
                                   "Only followers you accepted see these numbers. Never a place, name, date or encounter detail."))
                }

                ForEach(groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.keys, id: \.self) { key in
                            Toggle(isOn: Binding(get: { social.sharing.enabled.contains(key) },
                                                 set: { social.setSharing(key, $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        if let emoji = key.emoji { Text(emoji) }
                                        else { Image(systemName: key.symbol).foregroundColor(key.tint).frame(width: 20) }
                                        Text(key.title)
                                    }
                                    Text(key.explanation).font(.caption).foregroundColor(.secondary)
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
