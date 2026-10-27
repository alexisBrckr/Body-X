import Foundation
import FirebaseFirestore

enum FollowServiceError: Error, Equatable {
    case cannotFollowSelf
    case duplicateRequest
    case alreadyFollowing
    case blocked
    case requestNotFound
    case invalidServerData
}

@MainActor
protocol FollowService: AnyObject {
    func state(currentUID: String, otherUID: String) async throws -> FollowState
    func sendRequest(from requesterUID: String, to targetUID: String) async throws
    func acceptRequest(_ request: FollowRequest, currentUID: String) async throws
    func declineRequest(_ request: FollowRequest, currentUID: String) async throws
    func cancelRequest(_ request: FollowRequest, currentUID: String) async throws
    func receivedRequests(uid: String) async throws -> [FollowRequest]
    func sentRequests(uid: String) async throws -> [FollowRequest]
    func followerUIDs(uid: String) async throws -> [String]
    func followingUIDs(uid: String) async throws -> [String]
    func unfollow(followerUID: String, followingUID: String) async throws
    func removeFollower(ownerUID: String, followerUID: String) async throws
    func block(blockerUID: String, blockedUID: String) async throws
    func unblock(blockerUID: String, blockedUID: String) async throws
    func report(reporterUID: String, reportedUID: String, reason: String) async throws
    func observeChanges(
        uid: String,
        onChange: @escaping @MainActor () -> Void
    ) -> any SocialObservation
    func observeCounts(
        uid: String,
        onChange: @escaping @MainActor (SocialCounts?) -> Void
    ) -> any SocialObservation
}

@MainActor
final class FirebaseFollowService: FollowService {
    private let providedDatabase: Firestore?
    private lazy var database = providedDatabase ?? Firestore.firestore()
    private let callableClient: any FirebaseCallableClient

    init(
        database: Firestore? = nil,
        callableClient: (any FirebaseCallableClient)? = nil
    ) {
        self.providedDatabase = database
        self.callableClient = callableClient ?? FirebaseHTTPSCallableClient()
    }

    func state(currentUID: String, otherUID: String) async throws -> FollowState {
        let blockByMe = try await blockReference(blocker: currentUID, blocked: otherUID).getDocument()
        if blockByMe.exists { return .blockedByMe }

        let relationship = try await followReference(follower: currentUID, following: otherUID).getDocument()
        if relationship.exists { return .following }

        let sent = try await requestReference(requester: currentUID, target: otherUID).getDocument()
        if sent.exists { return .requestSent }

        let received = try await requestReference(requester: otherUID, target: currentUID).getDocument()
        if received.exists { return .requestReceived }

        return .none
    }

    func sendRequest(from requesterUID: String, to targetUID: String) async throws {
        guard requesterUID != targetUID else {
            throw FollowServiceError.cannotFollowSelf
        }

        _ = try await callableClient.call(
            "sendFollowRequest",
            payload: ["targetUID": targetUID]
        )
    }

    func acceptRequest(_ request: FollowRequest, currentUID: String) async throws {
        guard request.targetUID == currentUID else {
            throw FollowServiceError.requestNotFound
        }

        let requestDocument = requestReference(
            requester: request.requesterUID,
            target: request.targetUID
        )
        let relationship = followReference(
            follower: request.requesterUID,
            following: request.targetUID
        )

        _ = try await database.runTransaction { transaction, errorPointer in
            do {
                let snapshot = try transaction.getDocument(requestDocument)
                guard snapshot.exists else {
                    throw FollowServiceError.requestNotFound
                }
                transaction.setData([
                    "followerUID": request.requesterUID,
                    "followingUID": request.targetUID,
                    "createdAt": FieldValue.serverTimestamp(),
                    "schemaVersion": 1
                ], forDocument: relationship)
                transaction.deleteDocument(requestDocument)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }

    func declineRequest(_ request: FollowRequest, currentUID: String) async throws {
        guard request.targetUID == currentUID else {
            throw FollowServiceError.requestNotFound
        }
        try await requestReference(
            requester: request.requesterUID,
            target: request.targetUID
        ).delete()
    }

    func cancelRequest(_ request: FollowRequest, currentUID: String) async throws {
        guard request.requesterUID == currentUID else {
            throw FollowServiceError.requestNotFound
        }
        try await requestReference(
            requester: request.requesterUID,
            target: request.targetUID
        ).delete()
    }

    func receivedRequests(uid: String) async throws -> [FollowRequest] {
        let snapshot = try await database.collection("followRequests")
            .whereField("targetUID", isEqualTo: uid)
            .limit(to: 50)
            .getDocuments()
        return snapshot.documents.compactMap(Self.decodeRequest).sorted { $0.createdAt > $1.createdAt }
    }

    func sentRequests(uid: String) async throws -> [FollowRequest] {
        let snapshot = try await database.collection("followRequests")
            .whereField("requesterUID", isEqualTo: uid)
            .limit(to: 50)
            .getDocuments()
        return snapshot.documents.compactMap(Self.decodeRequest).sorted { $0.createdAt > $1.createdAt }
    }

    func followerUIDs(uid: String) async throws -> [String] {
        let snapshot = try await database.collection("follows")
            .whereField("followingUID", isEqualTo: uid)
            .limit(to: 100)
            .getDocuments()
        return snapshot.documents.compactMap { $0.data()["followerUID"] as? String }
    }

    func followingUIDs(uid: String) async throws -> [String] {
        let snapshot = try await database.collection("follows")
            .whereField("followerUID", isEqualTo: uid)
            .limit(to: 100)
            .getDocuments()
        return snapshot.documents.compactMap { $0.data()["followingUID"] as? String }
    }

    func unfollow(followerUID: String, followingUID: String) async throws {
        try await followReference(follower: followerUID, following: followingUID).delete()
    }

    func removeFollower(ownerUID: String, followerUID: String) async throws {
        try await followReference(follower: followerUID, following: ownerUID).delete()
    }

    func block(blockerUID: String, blockedUID: String) async throws {
        guard blockerUID != blockedUID else {
            throw FollowServiceError.cannotFollowSelf
        }

        _ = try await callableClient.call(
            "manageSocialBlock",
            payload: ["blockedUID": blockedUID, "blocked": true]
        )
    }

    func unblock(blockerUID: String, blockedUID: String) async throws {
        _ = try await callableClient.call(
            "manageSocialBlock",
            payload: ["blockedUID": blockedUID, "blocked": false]
        )
    }

    func report(reporterUID: String, reportedUID: String, reason: String) async throws {
        let cleanReason = InputSanitizer.cleanSingleLine(reason, maxLength: 240)
        guard reporterUID != reportedUID, !cleanReason.isEmpty else {
            throw FollowServiceError.invalidServerData
        }

        _ = try await callableClient.call(
            "reportSocialProfile",
            payload: [
                "reportedUID": reportedUID,
                "reason": cleanReason
            ]
        )
    }

    func observeChanges(
        uid: String,
        onChange: @escaping @MainActor () -> Void
    ) -> any SocialObservation {
        let queries = [
            database.collection("followRequests").whereField("targetUID", isEqualTo: uid),
            database.collection("followRequests").whereField("requesterUID", isEqualTo: uid),
            database.collection("follows").whereField("followingUID", isEqualTo: uid),
            database.collection("follows").whereField("followerUID", isEqualTo: uid)
        ]

        let registrations = queries.map { query in
            query.addSnapshotListener { _, error in
                guard error == nil else { return }
                Task { @MainActor in
                    onChange()
                }
            }
        }
        return FirestoreSocialObservation(registrations: registrations)
    }

    func observeCounts(
        uid: String,
        onChange: @escaping @MainActor (SocialCounts?) -> Void
    ) -> any SocialObservation {
        let registration = database.collection("socialCounters").document(uid)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    guard error == nil, let data = snapshot?.data() else {
                        onChange(nil)
                        return
                    }
                    func intValue(_ value: Any?) -> Int {
                        if let value = value as? Int { return value }
                        return (value as? NSNumber)?.intValue ?? 0
                    }
                    onChange(SocialCounts(
                        followerCount: max(0, intValue(data["followerCount"])),
                        followingCount: max(0, intValue(data["followingCount"])),
                        updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue() ?? Date()
                    ))
                }
            }
        return FirestoreSocialObservation(registrations: [registration])
    }

    private func requestReference(requester: String, target: String) -> DocumentReference {
        database.collection("followRequests").document(Self.pairID(requester, target))
    }

    private func followReference(follower: String, following: String) -> DocumentReference {
        database.collection("follows").document(Self.pairID(follower, following))
    }

    private func blockReference(blocker: String, blocked: String) -> DocumentReference {
        database.collection("blocks").document(Self.pairID(blocker, blocked))
    }

    private static func pairID(_ first: String, _ second: String) -> String {
        "\(first)_\(second)"
    }

    private static func decodeRequest(_ document: QueryDocumentSnapshot) -> FollowRequest? {
        let data = document.data()
        guard let requesterUID = data["requesterUID"] as? String,
              let targetUID = data["targetUID"] as? String,
              let stateValue = data["state"] as? String,
              let state = FollowRequestState(rawValue: stateValue),
              let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() else {
            return nil
        }
        return FollowRequest(
            id: document.documentID,
            requesterUID: requesterUID,
            targetUID: targetUID,
            createdAt: createdAt,
            state: state
        )
    }
}

@MainActor
private final class FirestoreSocialObservation: SocialObservation {
    private var registrations: [ListenerRegistration]

    init(registrations: [ListenerRegistration]) {
        self.registrations = registrations
    }

    func cancel() {
        registrations.forEach { $0.remove() }
        registrations.removeAll()
    }

    deinit {
        registrations.forEach { $0.remove() }
    }
}
