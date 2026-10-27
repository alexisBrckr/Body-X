import Foundation
import Observation

struct FollowRequestItem: Identifiable, Equatable {
    var id: String { request.id }
    let request: FollowRequest
    let profile: SocialProfile?
}

@MainActor
@Observable
final class FollowViewModel {
    private let followService: any FollowService
    private let profileService: any SocialProfileService
    private var currentUID: String?
    private var observation: (any SocialObservation)?
    private var countsObservation: (any SocialObservation)?
    private var refreshTask: Task<Void, Never>?
    private var activeSearchQuery = ""
    private var searchCursor: String?

    private(set) var searchResults: [SocialProfile] = []
    private(set) var receivedRequests: [FollowRequestItem] = []
    private(set) var sentRequests: [FollowRequestItem] = []
    private(set) var followers: [SocialProfile] = []
    private(set) var following: [SocialProfile] = []
    private(set) var isLoading = false
    private(set) var isSearching = false
    private(set) var isLoadingMore = false
    private(set) var canLoadMoreSearchResults = false
    private(set) var workingUserIDs: Set<String> = []
    private(set) var errorMessage: String?
    private(set) var noticeMessage: String?
    private(set) var counts: SocialCounts?

    init(
        followService: (any FollowService)? = nil,
        profileService: (any SocialProfileService)? = nil
    ) {
        self.followService = followService ?? FirebaseFollowService()
        self.profileService = profileService ?? FirebaseSocialProfileService()
    }

    func accountChanged(to uid: String?) async {
        observation?.cancel()
        observation = nil
        countsObservation?.cancel()
        countsObservation = nil
        refreshTask?.cancel()
        refreshTask = nil
        currentUID = uid
        searchResults = []
        receivedRequests = []
        sentRequests = []
        followers = []
        following = []
        errorMessage = nil
        noticeMessage = nil
        counts = nil
        activeSearchQuery = ""
        searchCursor = nil
        canLoadMoreSearchResults = false
        guard let uid else { return }
        observation = followService.observeChanges(uid: uid) { [weak self] in
            self?.scheduleRefresh()
        }
        countsObservation = followService.observeCounts(uid: uid) { [weak self] counts in
            self?.counts = counts
        }
        await refresh()
    }

    func refresh() async {
        guard let uid = currentUID, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let received = try await followService.receivedRequests(uid: uid)
            let sent = try await followService.sentRequests(uid: uid)
            let followerUIDs = try await followService.followerUIDs(uid: uid)
            let followingUIDs = try await followService.followingUIDs(uid: uid)

            receivedRequests = await hydrate(requests: received, useRequester: true)
            sentRequests = await hydrate(requests: sent, useRequester: false)
            followers = await hydrate(uids: followerUIDs)
            following = await hydrate(uids: followingUIDs)
        } catch {
            errorMessage = L10n.text(
                "Impossible de charger les abonnements.",
                "Unable to load follows."
            )
        }
    }

    func search(usernamePrefix: String) async {
        guard let uid = currentUID else { return }
        let normalized = SocialProfileValidation.normalizeUsername(usernamePrefix)
        guard normalized.count >= 2 else {
            activeSearchQuery = ""
            searchCursor = nil
            canLoadMoreSearchResults = false
            searchResults = []
            return
        }

        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        do {
            try await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let page = try await profileService.search(
                usernamePrefix: normalized,
                excludingUID: uid,
                limit: 20,
                after: nil
            )
            guard !Task.isCancelled,
                  normalized == SocialProfileValidation.normalizeUsername(usernamePrefix) else { return }
            activeSearchQuery = normalized
            searchResults = page.profiles
            searchCursor = page.nextCursor
            canLoadMoreSearchResults = page.nextCursor != nil
        } catch is CancellationError {
            return
        } catch {
            errorMessage = L10n.text(
                "La recherche est indisponible pour le moment.",
                "Search is currently unavailable."
            )
        }
    }

    func loadMoreSearchResults() async {
        guard let uid = currentUID,
              !isSearching,
              !isLoadingMore,
              canLoadMoreSearchResults,
              !activeSearchQuery.isEmpty,
              let searchCursor else { return }

        isLoadingMore = true
        errorMessage = nil
        defer { isLoadingMore = false }

        do {
            let page = try await profileService.search(
                usernamePrefix: activeSearchQuery,
                excludingUID: uid,
                limit: 20,
                after: searchCursor
            )
            let knownIDs = Set(searchResults.map(\.uid))
            searchResults.append(contentsOf: page.profiles.filter { !knownIDs.contains($0.uid) })
            self.searchCursor = page.nextCursor
            canLoadMoreSearchResults = page.nextCursor != nil
        } catch {
            errorMessage = L10n.text(
                "Impossible de charger davantage de profils.",
                "Unable to load more profiles."
            )
        }
    }

    func followState(for otherUID: String) async -> FollowState {
        guard let uid = currentUID else { return .none }
        return (try? await followService.state(currentUID: uid, otherUID: otherUID)) ?? .none
    }

    func sendRequest(to targetUID: String) async {
        guard let uid = currentUID else { return }
        await perform(for: targetUID) {
            try await followService.sendRequest(from: uid, to: targetUID)
        }
    }

    func accept(_ item: FollowRequestItem) async {
        guard let uid = currentUID else { return }
        await perform(for: item.request.requesterUID) {
            try await followService.acceptRequest(item.request, currentUID: uid)
        }
    }

    func decline(_ item: FollowRequestItem) async {
        guard let uid = currentUID else { return }
        await perform(for: item.request.requesterUID) {
            try await followService.declineRequest(item.request, currentUID: uid)
        }
    }

    func cancel(_ item: FollowRequestItem) async {
        guard let uid = currentUID else { return }
        await perform(for: item.request.targetUID) {
            try await followService.cancelRequest(item.request, currentUID: uid)
        }
    }

    func unfollow(_ profile: SocialProfile) async {
        guard let uid = currentUID else { return }
        await perform(for: profile.uid) {
            try await followService.unfollow(followerUID: uid, followingUID: profile.uid)
        }
    }

    func removeFollower(_ profile: SocialProfile) async {
        guard let uid = currentUID else { return }
        await perform(for: profile.uid) {
            try await followService.removeFollower(ownerUID: uid, followerUID: profile.uid)
        }
    }

    func block(_ otherUID: String) async {
        guard let uid = currentUID else { return }
        await perform(for: otherUID) {
            try await followService.block(blockerUID: uid, blockedUID: otherUID)
        }
    }

    func unblock(_ otherUID: String) async {
        guard let uid = currentUID else { return }
        await perform(for: otherUID) {
            try await followService.unblock(blockerUID: uid, blockedUID: otherUID)
        }
    }

    func report(_ otherUID: String, reason: String) async {
        guard let uid = currentUID else { return }
        await perform(for: otherUID, refreshAfter: false) {
            try await followService.report(
                reporterUID: uid,
                reportedUID: otherUID,
                reason: reason
            )
        }
    }

    func clearMessages() {
        errorMessage = nil
        noticeMessage = nil
    }

    private func perform(
        for uid: String,
        refreshAfter: Bool = true,
        operation: () async throws -> Void
    ) async {
        guard !workingUserIDs.contains(uid) else { return }
        workingUserIDs.insert(uid)
        errorMessage = nil
        defer { workingUserIDs.remove(uid) }

        do {
            try await operation()
            noticeMessage = L10n.text("Action effectuée.", "Action completed.")
            if refreshAfter {
                await refresh()
            }
        } catch {
            errorMessage = L10n.text(
                "Cette action n’a pas pu être effectuée.",
                "This action could not be completed."
            )
        }
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            } catch {
                return
            }
        }
    }

    private func hydrate(requests: [FollowRequest], useRequester: Bool) async -> [FollowRequestItem] {
        var items: [FollowRequestItem] = []
        for request in requests {
            let uid = useRequester ? request.requesterUID : request.targetUID
            let profile = try? await profileService.profile(uid: uid)
            items.append(FollowRequestItem(request: request, profile: profile))
        }
        return items
    }

    private func hydrate(uids: [String]) async -> [SocialProfile] {
        var profiles: [SocialProfile] = []
        for uid in uids {
            if let profile = try? await profileService.profile(uid: uid) {
                profiles.append(profile)
            }
        }
        return profiles.sorted {
            $0.normalizedUsername.localizedStandardCompare($1.normalizedUsername) == .orderedAscending
        }
    }
}
