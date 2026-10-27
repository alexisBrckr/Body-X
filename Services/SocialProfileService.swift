import Foundation
import FirebaseFirestore

enum SocialProfileServiceError: Error, Equatable {
    case invalidUsername(UsernameValidationError)
    case usernameUnavailable
    case profileNotFound
    case unauthenticated
    case invalidServerData
}

@MainActor
protocol SocialProfileService: AnyObject {
    func profile(uid: String) async throws -> SocialProfile?
    func isUsernameAvailable(_ username: String, for uid: String) async throws -> Bool
    func saveProfile(
        uid: String,
        displayName: String,
        username: String,
        avatarEmoji: String,
        avatarColorHex: String
    ) async throws -> SocialProfile
    func search(
        usernamePrefix: String,
        excludingUID: String,
        limit: Int,
        after cursor: String?
    ) async throws -> SocialProfileSearchPage
}

@MainActor
final class FirebaseSocialProfileService: SocialProfileService {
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

    func profile(uid: String) async throws -> SocialProfile? {
        let snapshot = try await database.collection("socialProfiles").document(uid).getDocument()
        guard snapshot.exists else { return nil }
        return try Self.decodeProfile(snapshot)
    }

    func isUsernameAvailable(_ username: String, for uid: String) async throws -> Bool {
        let normalized: String
        do {
            normalized = try SocialProfileValidation.validateUsername(username)
        } catch let error as UsernameValidationError {
            throw SocialProfileServiceError.invalidUsername(error)
        }

        let snapshot = try await database.collection("usernames").document(normalized).getDocument()
        guard snapshot.exists else { return true }
        return snapshot.data()?["uid"] as? String == uid
    }

    func saveProfile(
        uid: String,
        displayName: String,
        username: String,
        avatarEmoji: String,
        avatarColorHex: String
    ) async throws -> SocialProfile {
        let normalized: String
        do {
            normalized = try SocialProfileValidation.validateUsername(username)
        } catch let error as UsernameValidationError {
            throw SocialProfileServiceError.invalidUsername(error)
        }

        let cleanDisplayName = InputSanitizer.cleanSingleLine(displayName, maxLength: 60)
        guard !cleanDisplayName.isEmpty else {
            throw SocialProfileServiceError.invalidServerData
        }

        let cleanEmoji = InputSanitizer.cleanEmoji(avatarEmoji)
        let profileReference = database.collection("socialProfiles").document(uid)
        let usernameReference = database.collection("usernames").document(normalized)

        _ = try await database.runTransaction { transaction, errorPointer in
            do {
                let currentProfile = try transaction.getDocument(profileReference)
                let usernameSnapshot = try transaction.getDocument(usernameReference)

                if usernameSnapshot.exists,
                   usernameSnapshot.data()?["uid"] as? String != uid {
                    errorPointer?.pointee = NSError(
                        domain: "BodyX.SocialProfile",
                        code: 409,
                        userInfo: [NSLocalizedDescriptionKey: "username-unavailable"]
                    )
                    return nil
                }

                let oldUsername = currentProfile.data()?["normalizedUsername"] as? String
                if let oldUsername, oldUsername != normalized {
                    transaction.deleteDocument(
                        self.database.collection("usernames").document(oldUsername)
                    )
                }

                var profileData: [String: Any] = [
                    "uid": uid,
                    "displayName": cleanDisplayName,
                    "username": normalized,
                    "normalizedUsername": normalized,
                    "avatarEmoji": cleanEmoji,
                    "avatarColorHex": avatarColorHex,
                    "updatedAt": FieldValue.serverTimestamp(),
                    "schemaVersion": 1,
                    "isPrivate": true,
                    "isSearchable": true
                ]
                if let createdAt = currentProfile.data()?["createdAt"] {
                    profileData["createdAt"] = createdAt
                } else {
                    profileData["createdAt"] = FieldValue.serverTimestamp()
                }

                transaction.setData(profileData, forDocument: profileReference)
                transaction.setData([
                    "uid": uid,
                    "username": normalized,
                    "displayName": cleanDisplayName,
                    "avatarEmoji": cleanEmoji,
                    "avatarColorHex": avatarColorHex,
                    "updatedAt": FieldValue.serverTimestamp(),
                    "schemaVersion": 1
                ], forDocument: usernameReference)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }

        guard let profile = try await profile(uid: uid) else {
            throw SocialProfileServiceError.profileNotFound
        }
        return profile
    }

    func search(
        usernamePrefix: String,
        excludingUID: String,
        limit: Int = 20,
        after cursor: String? = nil
    ) async throws -> SocialProfileSearchPage {
        let prefix = SocialProfileValidation.normalizeUsername(usernamePrefix)
        guard !prefix.isEmpty else {
            return SocialProfileSearchPage(profiles: [], nextCursor: nil)
        }

        var payload: [String: Any] = [
            "prefix": prefix,
            "limit": max(1, min(limit, 20))
        ]
        if let cursor, !cursor.isEmpty {
            payload["cursor"] = cursor
        }
        let result = try await callableClient.call("searchSocialProfiles", payload: payload)
        let rows = result["profiles"] as? [[String: Any]] ?? []
        let profiles: [SocialProfile] = rows.compactMap { data -> SocialProfile? in
            guard let uid = data["uid"] as? String,
                  uid != excludingUID,
                  let username = data["username"] as? String,
                  let displayName = data["displayName"] as? String else {
                return nil
            }

            let milliseconds = (data["updatedAtMillis"] as? NSNumber)?.doubleValue ?? 0
            let updatedAt = milliseconds > 0
                ? Date(timeIntervalSince1970: milliseconds / 1_000)
                : Date()
            return SocialProfile(
                uid: uid,
                displayName: displayName,
                username: username,
                normalizedUsername: username,
                avatarEmoji: data["avatarEmoji"] as? String ?? "",
                avatarColorHex: data["avatarColorHex"] as? String ?? "#C084FC",
                createdAt: updatedAt,
                updatedAt: updatedAt
            )
        }

        return SocialProfileSearchPage(
            profiles: profiles,
            nextCursor: result["nextCursor"] as? String
        )
    }

    private static func decodeProfile(_ snapshot: DocumentSnapshot) throws -> SocialProfile {
        guard let data = snapshot.data(),
              let uid = data["uid"] as? String,
              let displayName = data["displayName"] as? String,
              let username = data["username"] as? String,
              let normalizedUsername = data["normalizedUsername"] as? String,
              let createdAt = (data["createdAt"] as? Timestamp)?.dateValue(),
              let updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue() else {
            throw SocialProfileServiceError.invalidServerData
        }

        return SocialProfile(
            uid: uid,
            displayName: displayName,
            username: username,
            normalizedUsername: normalizedUsername,
            avatarEmoji: data["avatarEmoji"] as? String ?? "",
            avatarColorHex: data["avatarColorHex"] as? String ?? "#C084FC",
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
