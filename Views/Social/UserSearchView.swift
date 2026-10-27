import SwiftUI

struct UserSearchView: View {
    @Environment(FollowViewModel.self) private var follows
    @State private var query = ""

    var body: some View {
        List {
            if follows.isSearching {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else if query.count >= 2 && follows.searchResults.isEmpty {
                ContentUnavailableView.search(text: query)
                if follows.canLoadMoreSearchResults {
                    Button(L10n.text("Rechercher plus loin", "Search further")) {
                        Task { await follows.loadMoreSearchResults() }
                    }
                }
            } else {
                ForEach(follows.searchResults) { profile in
                    NavigationLink {
                        SocialProfileDetailView(profile: profile)
                    } label: {
                        SocialProfileRow(profile: profile)
                    }
                    .task {
                        if profile.id == follows.searchResults.last?.id {
                            await follows.loadMoreSearchResults()
                        }
                    }
                }

                if follows.isLoadingMore {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            }

            if query.count < 2 {
                ContentUnavailableView(
                    L10n.text("Recherche par pseudonyme", "Search by username"),
                    systemImage: "at",
                    description: Text(L10n.text(
                        "Saisis au moins deux caractères. Les adresses e-mail ne sont jamais recherchables.",
                        "Enter at least two characters. Email addresses can never be searched."
                    ))
                )
            }
        }
        .navigationTitle(L10n.text("Rechercher", "Search"))
        .searchable(text: $query, prompt: L10n.text("@pseudo", "@username"))
        .task(id: query) {
            await follows.search(usernamePrefix: query)
        }
    }
}

struct SocialProfileDetailView: View {
    @Environment(FollowViewModel.self) private var follows
    @Environment(SharedStatisticsViewModel.self) private var sharedStatistics

    let profile: SocialProfile

    @State private var followState: FollowState = .none
    @State private var isLoading = true
    @State private var showBlockConfirmation = false
    @State private var showReportSheet = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    SocialAvatarView(
                        emoji: profile.avatarEmoji,
                        colorHex: profile.avatarColorHex,
                        displayName: profile.displayName,
                        size: 92
                    )
                    Text(profile.displayName)
                        .font(.title2.bold())
                    Text("@\(profile.username)")
                        .foregroundStyle(.secondary)
                    Label(
                        L10n.text("Compte privé", "Private account"),
                        systemImage: "lock.fill"
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    if followState == .following,
                       let counts = sharedStatistics.viewedCounts,
                       sharedStatistics.observedOwnerUID == profile.uid {
                        SocialCountsView(
                            followerCount: counts.followerCount,
                            followingCount: counts.followingCount
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)

                followAction
            }

            if followState == .following {
                if let statistics = sharedStatistics.viewedStatistics,
                   sharedStatistics.observedOwnerUID == profile.uid {
                    SharedStatisticsView(statistics: statistics)
                } else if !isLoading {
                    Section {
                        ContentUnavailableView(
                            L10n.text("Aucune statistique partagée", "No shared statistics"),
                            systemImage: "chart.bar.xaxis"
                        )
                    }
                }
            } else {
                Section {
                    ContentUnavailableView(
                        L10n.text("Compte privé", "Private account"),
                        systemImage: "lock.fill",
                        description: Text(L10n.text(
                            "Les statistiques restent masquées tant que la demande n’est pas acceptée.",
                            "Statistics remain hidden until the request is accepted."
                        ))
                    )
                }
            }
        }
        .navigationTitle(profile.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if followState == .blockedByMe {
                        Button {
                            Task { await unblock() }
                        } label: {
                            Label(L10n.text("Débloquer", "Unblock"), systemImage: "person.crop.circle.badge.checkmark")
                        }
                    } else {
                        Button(role: .destructive) {
                            showBlockConfirmation = true
                        } label: {
                            Label(L10n.text("Bloquer", "Block"), systemImage: "hand.raised.fill")
                        }
                    }

                    Button(role: .destructive) {
                        showReportSheet = true
                    } label: {
                        Label(L10n.text("Signaler", "Report"), systemImage: "exclamationmark.bubble.fill")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task {
            await reload()
        }
        .onDisappear {
            sharedStatistics.stopObservingStatistics()
        }
        .confirmationDialog(
            L10n.text("Bloquer cet utilisateur ?", "Block this user?"),
            isPresented: $showBlockConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.text("Bloquer", "Block"), role: .destructive) {
                Task {
                    await follows.block(profile.uid)
                    await reload()
                }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Les demandes, abonnements et accès aux statistiques seront révoqués.",
                "Requests, follows, and statistics access will be revoked."
            ))
        }
        .sheet(isPresented: $showReportSheet) {
            ReportProfileView(profile: profile)
        }
    }

    @ViewBuilder
    private var followAction: some View {
        switch followState {
        case .none:
            Button {
                Task {
                    await follows.sendRequest(to: profile.uid)
                    await reload()
                }
            } label: {
                Label(L10n.text("Demander à suivre", "Request to follow"), systemImage: "person.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.themeAccent)

        case .requestSent:
            Button(role: .destructive) {
                guard let item = follows.sentRequests.first(where: {
                    $0.request.targetUID == profile.uid
                }) else { return }
                Task {
                    await follows.cancel(item)
                    await reload()
                }
            } label: {
                Label(L10n.text("Annuler la demande", "Cancel request"), systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }

        case .requestReceived:
            HStack {
                Button(L10n.text("Accepter", "Accept")) {
                    guard let item = follows.receivedRequests.first(where: {
                        $0.request.requesterUID == profile.uid
                    }) else { return }
                    Task {
                        await follows.accept(item)
                        await reload()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)

                Button(L10n.text("Refuser", "Decline"), role: .destructive) {
                    guard let item = follows.receivedRequests.first(where: {
                        $0.request.requesterUID == profile.uid
                    }) else { return }
                    Task {
                        await follows.decline(item)
                        await reload()
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)

        case .following:
            Button(role: .destructive) {
                Task {
                    await follows.unfollow(profile)
                    await reload()
                }
            } label: {
                Label(L10n.text("Ne plus suivre", "Unfollow"), systemImage: "person.badge.minus")
                    .frame(maxWidth: .infinity)
            }

        case .blockedByMe:
            Label(L10n.text("Utilisateur bloqué", "Blocked user"), systemImage: "hand.raised.fill")
                .frame(maxWidth: .infinity)
                .foregroundStyle(.secondary)

        case .blockedByOtherUser:
            Label(L10n.text("Profil indisponible", "Profile unavailable"), systemImage: "person.crop.circle.badge.xmark")
                .frame(maxWidth: .infinity)
                .foregroundStyle(.secondary)
        }
    }

    private func reload() async {
        isLoading = true
        followState = await follows.followState(for: profile.uid)
        if followState == .following {
            sharedStatistics.startObservingStatistics(ownerUID: profile.uid)
        } else {
            sharedStatistics.stopObservingStatistics()
        }
        isLoading = false
    }

    private func unblock() async {
        await follows.unblock(profile.uid)
        await reload()
    }
}

private struct SocialCountsView: View {
    let followerCount: Int
    let followingCount: Int

    var body: some View {
        HStack(spacing: 28) {
            VStack {
                Text(followerCount, format: .number)
                    .font(.headline)
                Text(L10n.text("Abonnés", "Followers"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack {
                Text(followingCount, format: .number)
                    .font(.headline)
                Text(L10n.text("Abonnements", "Following"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SharedStatisticsView: View {
    let statistics: SharedStatistics

    var body: some View {
        Section {
            if let value = statistics.bodyCount {
                LabeledContent("Bodycount", value: "\(value)")
            }
            if let value = statistics.preliCount {
                LabeledContent("Prelicount", value: "\(value)")
            }
            if let value = statistics.kissCount {
                LabeledContent("Kisscount", value: "\(value)")
            }
            if let value = statistics.uniquePeopleCount {
                LabeledContent(L10n.text("Personnes uniques", "Unique people"), value: "\(value)")
            }
            if let value = statistics.currentYearCount {
                LabeledContent(L10n.text("Cette année", "This year"), value: "\(value)")
            }
            if let value = statistics.averageRating {
                LabeledContent(L10n.text("Note moyenne", "Average rating"), value: String(format: "%.1f", value))
            }
            if let value = statistics.topCity {
                LabeledContent(L10n.text("Ville principale", "Top city"), value: value)
            }
            if let values = statistics.monthlyTrend {
                DisclosureGroup(L10n.text("Évolution mensuelle", "Monthly trend")) {
                    ForEach(values.keys.sorted(), id: \.self) { key in
                        LabeledContent(key, value: "\(values[key] ?? 0)")
                    }
                }
            }
            if let values = statistics.contextBreakdown {
                DisclosureGroup(L10n.text("Contextes", "Contexts")) {
                    ForEach(values.keys.sorted(), id: \.self) { key in
                        LabeledContent(key, value: "\(values[key] ?? 0)")
                    }
                }
            }
            if let values = statistics.activityHeatmap {
                LabeledContent(
                    L10n.text("Jours d’activité partagés", "Shared activity days"),
                    value: "\(values.filter { $0.value > 0 }.count)"
                )
            }
        } header: {
            Text(L10n.text("Statistiques autorisées", "Allowed statistics"))
        } footer: {
            Text(L10n.text(
                "Une révocation bloque les lectures futures, mais ne peut pas effacer une capture d’écran déjà réalisée.",
                "Revocation blocks future reads but cannot erase an existing screenshot."
            ))
        }
    }
}

private struct ReportProfileView: View {
    @Environment(FollowViewModel.self) private var follows
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile
    @State private var reason = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        L10n.text("Motif du signalement", "Reason for report"),
                        text: $reason,
                        axis: .vertical
                    )
                    .lineLimit(3...6)
                } footer: {
                    Text(L10n.text(
                        "Le signalement est privé et ne sera pas visible par cet utilisateur.",
                        "The report is private and will not be visible to this user."
                    ))
                }
            }
            .navigationTitle(L10n.text("Signaler le profil", "Report profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Annuler", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("Envoyer", "Send")) {
                        Task {
                            await follows.report(profile.uid, reason: reason)
                            dismiss()
                        }
                    }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
