import SwiftUI
import MapKit

// MARK: - Fiche d'une personne (profil à la façon d'un réseau social)

/// Profil d'une personne : photo, bio, relation, puis ce qu'elle partage avec toi (statistiques, carte).
struct FriendDetailView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile
    @State private var tab: Tab = .stats
    @State private var showUnfollow = false
    @State private var moderation = ModerationState()

    private enum Tab: Hashable { case stats, map }

    /// La version la plus complète du profil (la recherche ne renvoie pas la bio).
    private var current: SocialProfile {
        (social.following.map(\.profile) + social.followers.map(\.profile)).first { $0.userID == profile.userID } ?? profile
    }
    private var status: FollowStatus? { social.followStatus(of: profile.userID) }
    private var stats: SharedStats? { social.friendStats[profile.userID] }
    private var followsMe: Bool { social.followsMe(profile.userID) }
    private var canShareWithThem: Bool { followsMe }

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
                header
                actions
                if status == .accepted { sharedContent }
                else if status == nil || status == .pending {
                    InlineEmpty(icon: "lock.fill",
                                text: L10n.text("Abonne-toi pour voir ce que cette personne partage avec toi.",
                                                "Follow to see what this person shares with you."))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .background(Color.themeBlack.ignoresSafeArea())
        .navigationTitle(current.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if status != nil {
                        Button(role: .destructive) { showUnfollow = true } label: {
                            Label(status == .pending ? L10n.text("Annuler la demande", "Cancel request")
                                                     : L10n.text("Ne plus suivre", "Unfollow"), systemImage: "person.fill.xmark")
                        }
                    }
                    ModerationButtons(profile: current, state: $moderation)
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .moderationDialogs($moderation, onBlocked: { dismiss() })
        .confirmationDialog(L10n.text("Ne plus suivre \(current.title) ?", "Unfollow \(current.title)?"),
                            isPresented: $showUnfollow, titleVisibility: .visible) {
            Button(L10n.text("Ne plus suivre", "Unfollow"), role: .destructive) {
                Task { await social.remove(current); dismiss() }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        }
        .onChange(of: stats?.hasMap) { _, hasMap in if hasMap != true, tab == .map { tab = .stats } }
    }

    private var header: some View {
        VStack(spacing: 6) {
            FriendAvatar(profile: current, size: 104).padding(.top, 8)
            Text(current.title).font(.title2.weight(.bold)).padding(.top, 6)
            if !current.displayName.isEmpty {
                Text("@" + current.username).font(.subheadline).foregroundColor(.secondary)
            }
            if let bio = current.bio, !bio.isEmpty {
                Text(bio).font(.subheadline).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.top, 4)
            }
            if followsMe {
                Text(status == .accepted ? L10n.text("Vous vous suivez", "You follow each other")
                                         : L10n.text("Te suit", "Follows you"))
                    .font(.caption.weight(.semibold)).foregroundColor(.themeAccent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.themeAccent.opacity(0.14), in: Capsule())
                    .padding(.top, 6)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            switch status {
            case nil:
                Button { Task { await social.follow(current) } } label: {
                    Text(followsMe ? L10n.text("Suivre en retour", "Follow back") : L10n.text("Suivre", "Follow"))
                        .font(.subheadline.weight(.semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(Color.themeAccent, in: Capsule())
                }
                .buttonStyle(.plain)
            case .pending:
                Text(L10n.text("Demande envoyée", "Request sent"))
                    .font(.subheadline.weight(.semibold)).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Color.secondary.opacity(0.16), in: Capsule())
            case .accepted:
                EmptyView()
            }

            if canShareWithThem {
                NavigationLink { FriendSharingView(viewer: current) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person.2.badge.gearshape.fill").foregroundColor(.themeAccent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.text("Ce que je partage avec lui", "What I share with them"))
                                .font(.subheadline.weight(.semibold))
                            Text(SharingSummary.text(for: social.grant(for: profile.userID)))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                    }
                    .padding(12)
                    .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var sharedContent: some View {
        let hasMap = stats?.hasMap == true
        if hasMap {
            Picker("", selection: $tab) {
                Text(L10n.text("Statistiques", "Statistics")).tag(Tab.stats)
                Text(L10n.text("Carte", "Map")).tag(Tab.map)
            }
            .pickerStyle(.segmented)
        }
        if tab == .map && hasMap {
            NavigationLink { FriendMapScreen(profile: current) } label: {
                FriendMapPreview(profile: current)
            }
            .buttonStyle(.plain)
        } else if let stats, !stats.isEmpty {
            StatTilesGrid(stats: stats, mine: social.currentValues())
            if let updatedText { Text(updatedText).font(.caption).foregroundColor(.secondary) }
        } else {
            InlineEmpty(icon: "eye.slash", text: L10n.text("\(current.title) ne partage aucune statistique avec toi.",
                                                            "\(current.title) shares no statistics with you."))
        }
    }
}

// MARK: - Résumé de ce que je partage

enum SharingSummary {
    static func text(for grant: ShareGrant) -> String {
        if grant.isEmpty { return L10n.text("Rien n'est partagé", "Nothing shared") }
        var parts: [String] = []
        if !grant.stats.isEmpty {
            parts.append(L10n.text("\(grant.stats.count) statistique\(grant.stats.count > 1 ? "s" : "")",
                                   "\(grant.stats.count) statistic\(grant.stats.count > 1 ? "s" : "")"))
        }
        if grant.map { parts.append(L10n.text("carte entière", "full map")) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Carte d'un ami

private extension MapPointType {
    var emoji: String {
        switch self { case .body: return "🔥"; case .kiss: return "😘"; case .preli: return "✨" }
    }
    var tint: Color {
        switch self { case .body: return .themeAccent; case .kiss: return .blue; case .preli: return .themePink }
    }
    var title: String {
        switch self { case .body: return "Body"; case .kiss: return "Kiss"; case .preli: return "Preli" }
    }
}

/// Plusieurs rencontres au même endroit forment un seul repère.
private struct FriendMapPin: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let points: [SharedMapPoint]
    var primaryType: MapPointType { points.first?.types.first ?? .body }
}

private func friendPins(_ points: [SharedMapPoint], filter: MapPointType?) -> [FriendMapPin] {
    var groups: [String: [SharedMapPoint]] = [:]
    for point in points where filter == nil || point.types.contains(filter!) {
        let key = "\(Int((point.latitude * 100_000).rounded())),\(Int((point.longitude * 100_000).rounded()))"
        groups[key, default: []].append(point)
    }
    return groups.map { key, list in
        let sorted = list.sorted { $0.month > $1.month }
        return FriendMapPin(id: key, coordinate: CLLocationCoordinate2D(latitude: sorted[0].latitude, longitude: sorted[0].longitude),
                            points: sorted)
    }
    .sorted { $0.id < $1.id }
}

private func fittingRegion(_ pins: [FriendMapPin]) -> MKCoordinateRegion {
    guard !pins.isEmpty else {
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.5, longitude: 2.3),
                                  span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8))
    }
    let lats = pins.map(\.coordinate.latitude), lons = pins.map(\.coordinate.longitude)
    let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
    return MKCoordinateRegion(center: center, span: MKCoordinateSpan(
        latitudeDelta: min(max((lats.max()! - lats.min()!) * 1.6, 0.08), 160),
        longitudeDelta: min(max((lons.max()! - lons.min()!) * 1.6, 0.08), 340)))
}

private struct FriendPinView: View {
    let pin: FriendMapPin
    var selected = false

    var body: some View {
        Text(pin.primaryType.emoji)
            .font(.system(size: 18))
            .frame(width: 38, height: 38)
            .background(pin.primaryType.tint.opacity(0.9), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))
            .overlay(alignment: .topTrailing) {
                if pin.points.count > 1 {
                    Text("\(pin.points.count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded)).foregroundColor(.white)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Color.black.opacity(0.75), in: Circle())
                        .offset(x: 7, y: -7)
                }
            }
            .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 2)
            .scaleEffect(selected ? 1.2 : 1)
            .animation(.spring(response: 0.3), value: selected)
    }
}

/// Aperçu fixe (non interactif) dans la fiche ; toucher l'ouvre en plein écran.
private struct FriendMapPreview: View {
    @EnvironmentObject private var social: SocialCoordinator
    let profile: SocialProfile
    @State private var map: SharedMap?
    @State private var failed = false

    var body: some View {
        let pins = friendPins(map?.points ?? [], filter: nil)
        ZStack(alignment: .bottomLeading) {
            Map(initialPosition: .region(fittingRegion(pins))) {
                ForEach(pins) { pin in
                    Annotation("", coordinate: pin.coordinate) { FriendPinView(pin: pin) }
                }
            }
            .allowsHitTesting(false)
            .id(pins.count)
            HStack(spacing: 6) {
                Image(systemName: "map.fill")
                Text(map == nil ? (failed ? L10n.text("Carte indisponible", "Map unavailable") : L10n.text("Chargement…", "Loading…"))
                               : L10n.text("Ouvrir la carte · \(map?.points.count ?? 0) lieux", "Open map · \(map?.points.count ?? 0) places"))
                    .font(.footnote.weight(.semibold))
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption)
            }
            .padding(.horizontal, 12).frame(height: 38).frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task {
            map = await social.loadFriendMap(profile.userID)
            failed = map == nil
        }
    }
}

/// Carte interactive complète d'un ami.
struct FriendMapScreen: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile
    @State private var map: SharedMap?
    @State private var loaded = false
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?
    @State private var satellite = false
    @State private var filter: MapPointType?

    private var pins: [FriendMapPin] { friendPins(map?.points ?? [], filter: filter) }
    private var selectedPin: FriendMapPin? { pins.first { $0.id == selected } }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $position) {
                ForEach(pins) { pin in
                    Annotation("", coordinate: pin.coordinate) {
                        FriendPinView(pin: pin, selected: selected == pin.id)
                            .onTapGesture { withAnimation(.spring()) { selected = pin.id } }
                    }
                }
            }
            .mapStyle(satellite ? .imagery : .standard)
            .mapControls { MapCompass(); MapScaleView() }
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 8) {
                controls
                Text(L10n.text("Carte de \(profile.title)", "\(profile.title)'s map"))
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, 12)
            .clearsFloatingTabBar()

            if let pin = selectedPin { card(pin).padding(.bottom, 8).transition(.move(edge: .bottom).combined(with: .opacity)) }
            else if loaded && (map?.points.isEmpty ?? true) {
                InlineEmpty(icon: "map", text: L10n.text("Aucun lieu sur cette carte pour l'instant.", "No places on this map yet."))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).padding()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            map = await social.loadFriendMap(profile.userID)
            loaded = true
            withAnimation(.easeInOut(duration: 0.35)) { position = .region(fittingRegion(pins)) }
        }
        .onChange(of: filter) { _, _ in
            selected = nil
            withAnimation { position = .region(fittingRegion(pins)) }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
            }
            .foregroundColor(.primary)
            .accessibilityLabel(L10n.text("Retour", "Back"))
            Menu {
                Button { filter = nil } label: {
                    Label(L10n.text("Toutes", "All"), systemImage: filter == nil ? "checkmark" : "mappin.and.ellipse")
                }
                ForEach(MapPointType.allCases, id: \.self) { type in
                    Button { filter = type } label: { Label(type.title, systemImage: filter == type ? "checkmark" : "circle") }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    Text(filter?.title ?? L10n.text("Tous", "All")).font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .foregroundColor(.primary)
            Picker("", selection: $satellite) {
                Text(L10n.text("Plan", "Map")).tag(false)
                Text("Satellite").tag(true)
            }
            .pickerStyle(.segmented).frame(maxWidth: 190).padding(6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            Spacer()
        }
    }

    private func card(_ pin: FriendMapPin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pin.points.first.map { $0.city.isEmpty ? L10n.text("Lieu", "Place") : $0.city } ?? "")
                        .font(.system(size: 15, weight: .semibold))
                    Text(L10n.encounterCount(pin.points.count)).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button { withAnimation { selected = nil } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(.secondary)
                }
                .accessibilityLabel(L10n.text("Fermer", "Close"))
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(pin.points.enumerated()), id: \.offset) { index, point in
                        HStack(spacing: 8) {
                            Text(point.types.map(\.emoji).joined()).font(.system(size: 18))
                            Text(point.types.map(\.title).joined(separator: " · ")).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(Self.monthText(point.month)).font(.footnote).foregroundColor(.secondary)
                        }
                        .padding(.vertical, 8)
                        if index < pin.points.count - 1 { Divider() }
                    }
                }
            }
            .frame(maxHeight: 150)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 12)
    }

    private static func monthText(_ month: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM"
        guard let date = parser.date(from: month) else { return month }
        let out = DateFormatter()
        out.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        out.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return out.string(from: date).capitalized
    }
}

// MARK: - Ce que je partage (vue d'ensemble)

struct SharingOverviewView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill").foregroundColor(.themeAccent)
                        Text(L10n.text("Rien n'est partagé par défaut. Tu choisis, ami par ami, les statistiques et la carte qu'il peut voir.",
                                       "Nothing is shared by default. You choose, friend by friend, which statistics and map they can see."))
                            .font(.footnote).foregroundColor(.secondary)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if social.viewers.isEmpty {
                        InlineEmpty(icon: "person.2", text: L10n.text("Personne ne te suit pour l'instant. Tu pourras régler le partage dès qu'un ami t'aura rejoint.",
                                                                       "Nobody follows you yet. You can set up sharing as soon as a friend joins."))
                    }
                    if social.viewers.count > 1 {
                        NavigationLink { AllViewersSharingView() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.3.fill").foregroundColor(.themeAccent)
                                    .frame(width: 42, height: 42)
                                    .background(Color.themeAccent.opacity(0.15), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.text("Même réglage pour tous", "Same setting for everyone")).font(.body.weight(.semibold))
                                    Text(L10n.text("Applique d'un coup à tous tes abonnés", "Apply to all your followers at once"))
                                        .font(.footnote).foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                            }
                            .padding(12)
                            .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(social.viewers) { viewer in
                        NavigationLink { FriendSharingView(viewer: viewer) } label: {
                            HStack(spacing: 12) {
                                FriendAvatar(profile: viewer, size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(viewer.title).font(.body.weight(.semibold))
                                    Text(SharingSummary.text(for: social.grant(for: viewer.userID)))
                                        .font(.footnote)
                                        .foregroundColor(social.grant(for: viewer.userID).isEmpty ? .secondary : .themeAccent)
                                }
                                Spacer()
                                if social.grant(for: viewer.userID).map {
                                    Image(systemName: "map.fill").font(.footnote).foregroundColor(.themeAccent)
                                }
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                            }
                            .padding(12)
                            .background(Color.themeSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background(Color.themeBlack.ignoresSafeArea())
            .navigationTitle(L10n.text("Ce que je partage", "What I share"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("OK", "Done")) { dismiss() } } }
        }
        .tint(.themeAccent)
    }
}

// MARK: - Interrupteurs de statistiques (un ami, ou tous)

struct GrantStatSections: View {
    @Binding var grant: ShareGrant

    private let groups: [(title: String, keys: [StatKey])] = [
        (L10n.text("Compteurs", "Counters"), [.bodyCount, .kissCount, .preliCount, .totalCount, .peopleCount]),
        (L10n.text("Rythme", "Pace"), [.yearCount, .monthCount, .perMonth, .bestMonthCount]),
        (L10n.text("Qualité et fidélité", "Quality and loyalty"), [.avgRating, .repeatPeople, .meetAgainPct, .longestGapDays])
    ]

    var body: some View {
        ForEach(groups, id: \.title) { group in
            Section(group.title) {
                ForEach(group.keys, id: \.self) { key in
                    Toggle(isOn: Binding(get: { grant.stats.contains(key) }, set: { on in
                        if on { grant.stats.insert(key) } else { grant.stats.remove(key) }
                    })) {
                        HStack(spacing: 8) {
                            if let emoji = key.emoji { Text(emoji).frame(width: 22) }
                            else { Image(systemName: key.symbol).foregroundColor(key.tint).frame(width: 22) }
                            Text(key.title)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Même réglage pour tous mes abonnés

struct AllViewersSharingView: View {
    @EnvironmentObject private var social: SocialCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ShareGrant()
    @State private var confirm = false

    private var count: Int { social.viewers.count }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $draft.map) { Label(L10n.text("Ma carte", "My map"), systemImage: "map.fill") }
            } header: {
                Text(L10n.text("Carte", "Map"))
            } footer: {
                Text(L10n.text("Toute ta carte, interactive : position exacte des lieux, type, mois et ville. Jamais les prénoms, notes ni photos.",
                               "Your whole map, interactive: exact places, type, month and city. Never names, notes or photos."))
            }
            GrantStatSections(grant: $draft)
            Section {
                Button(L10n.text("Tout activer (sauf la carte)", "Enable all (except map)")) { draft.stats = Set(StatKey.allCases) }
                Button(L10n.text("Appliquer à mes \(count) abonnés", "Apply to my \(count) followers")) { confirm = true }
                    .fontWeight(.semibold)
                    .disabled(count == 0)
            } footer: {
                Text(L10n.text("Remplace le réglage de chacun de tes abonnés actuels. Un futur abonné ne verra rien tant que tu ne l'as pas choisi.",
                               "Replaces the setting of each current follower. A future follower sees nothing until you choose."))
            }
        }
        .navigationTitle(L10n.text("Même réglage pour tous", "Same setting for everyone"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(L10n.text("Appliquer à tes \(count) abonnés ?", "Apply to your \(count) followers?"),
                            isPresented: $confirm, titleVisibility: .visible) {
            Button(L10n.text("Appliquer à tous", "Apply to all")) {
                social.applyGrantToAllViewers(draft)
                dismiss()
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(draft.map
                 ? L10n.text("Tous tes abonnés verront tous tes lieux avec leur position exacte, envoyés au serveur en clair. Leurs réglages actuels seront remplacés.",
                             "All your followers will see all your places with their exact position, sent to the server unencrypted. Their current settings will be replaced.")
                 : L10n.text("Leurs réglages actuels seront remplacés.", "Their current settings will be replaced."))
        }
    }
}

// MARK: - Réglages de partage pour un ami

struct FriendSharingView: View {
    @EnvironmentObject private var social: SocialCoordinator
    let viewer: SocialProfile
    @State private var confirmMap = false

    private var grant: ShareGrant { social.grant(for: viewer.userID) }
    private var preview: SharedStats {
        SharedStats(values: social.currentValues().filter { grant.stats.contains($0.key) })
    }
    /// Les autres amis dont je peux reprendre les réglages.
    private var templates: [SocialProfile] {
        social.viewers.filter { $0.userID != viewer.userID && !social.grant(for: $0.userID).isEmpty }
    }

    var body: some View {
        Form {
            Section {
                if grant.isEmpty {
                    Label(L10n.text("\(viewer.title) ne voit rien de toi", "\(viewer.title) sees nothing of yours"), systemImage: "eye.slash")
                        .font(.subheadline).foregroundColor(.secondary)
                } else {
                    if !preview.isEmpty {
                        StatTilesGrid(stats: preview)
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    }
                    if grant.map {
                        Label(L10n.text("Ta carte entière, interactive", "Your full, interactive map"), systemImage: "map.fill")
                            .font(.subheadline)
                    }
                }
            } header: {
                Text(L10n.text("Ce que voit \(viewer.title)", "What \(viewer.title) sees"))
            }

            Section {
                Toggle(isOn: Binding(get: { grant.map }, set: { on in
                    if on { confirmMap = true } else { var g = grant; g.map = false; social.setGrant(g, for: viewer.userID) }
                })) {
                    Label(L10n.text("Ma carte", "My map"), systemImage: "map.fill")
                }
            } header: {
                Text(L10n.text("Carte", "Map"))
            } footer: {
                Text(L10n.text("Toute ta carte, interactive : la position exacte des lieux, le type de rencontre, le mois et la ville. Jamais les prénoms, notes ni photos.",
                               "Your whole map, interactive: exact places, type of encounter, month and city. Never names, notes or photos."))
            }

            GrantStatSections(grant: Binding(get: { grant }, set: { social.setGrant($0, for: viewer.userID) }))

            Section {
                if !templates.isEmpty {
                    Menu {
                        ForEach(templates) { other in
                            Button {
                                social.copyGrant(from: other.userID, to: viewer.userID)
                            } label: {
                                Text("\(other.title) · \(SharingSummary.text(for: social.grant(for: other.userID)))")
                            }
                        }
                    } label: {
                        Label(L10n.text("Reprendre les réglages d'un autre ami", "Copy another friend's settings"),
                              systemImage: "doc.on.doc")
                    }
                }
                Button(L10n.text("Tout activer (sauf la carte)", "Enable all (except map)")) {
                    var g = grant; g.stats = Set(StatKey.allCases); social.setGrant(g, for: viewer.userID)
                }
                Button(L10n.text("Ne plus rien partager", "Stop sharing everything"), role: .destructive) {
                    social.setGrant(ShareGrant(), for: viewer.userID)
                }
                .disabled(grant.isEmpty)
            }
        }
        .navigationTitle(viewer.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(L10n.text("Partager ta carte avec \(viewer.title) ?", "Share your map with \(viewer.title)?"),
                            isPresented: $confirmMap, titleVisibility: .visible) {
            Button(L10n.text("Partager ma carte", "Share my map")) {
                var g = grant; g.map = true; social.setGrant(g, for: viewer.userID)
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("\(viewer.title) verra tous tes lieux, avec leur position exacte. Les lieux sont envoyés au serveur en clair, contrairement à ton journal. Tu peux arrêter à tout moment.",
                           "\(viewer.title) will see all your places with their exact position. Places are sent to the server unencrypted, unlike your journal. You can stop at any time."))
        }
    }
}
