import Foundation
import FirebaseFirestore

@MainActor
protocol UserProfileService: AnyObject {
    func createOrLoadProfile(for account: AuthenticatedAccount) async throws -> AccountProfile
}

@MainActor
final class FirebaseUserProfileService: UserProfileService {
    private let providedDatabase: Firestore?
    private lazy var database = providedDatabase ?? Firestore.firestore()

    init(database: Firestore? = nil) {
        self.providedDatabase = database
    }

    func createOrLoadProfile(for account: AuthenticatedAccount) async throws -> AccountProfile {
        let document = database.collection("accountProfiles").document(account.uid)
        let suggestedDisplayName = Self.sanitizedDisplayName(
            account.displayName,
            fallbackEmail: account.email
        )

        _ = try await database.runTransaction { transaction, errorPointer in
            do {
                let snapshot = try transaction.getDocument(document)
                guard !snapshot.exists else {
                    return nil
                }

                var data: [String: Any] = [
                    "uid": account.uid,
                    "displayName": suggestedDisplayName,
                    "createdAt": FieldValue.serverTimestamp(),
                    "schemaVersion": 1
                ]
                if let photoURL = account.photoURL {
                    data["photoURL"] = photoURL.absoluteString
                }

                transaction.setData(data, forDocument: document)
                return nil
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }

        let snapshot = try await document.getDocument()
        return Self.makeProfile(from: snapshot, fallbackAccount: account)
    }

    private static func makeProfile(
        from snapshot: DocumentSnapshot,
        fallbackAccount: AuthenticatedAccount
    ) -> AccountProfile {
        let data = snapshot.data() ?? [:]
        let displayName = data["displayName"] as? String
        let photoURLString = data["photoURL"] as? String
        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        let resolvedDisplayName: String
        if let displayName, !displayName.isEmpty {
            resolvedDisplayName = displayName
        } else {
            resolvedDisplayName = sanitizedDisplayName(
                fallbackAccount.displayName,
                fallbackEmail: fallbackAccount.email
            )
        }

        return AccountProfile(
            uid: fallbackAccount.uid,
            displayName: resolvedDisplayName,
            photoURL: photoURLString.flatMap(URL.init(string:)) ?? fallbackAccount.photoURL,
            createdAt: createdAt
        )
    }

    private static func sanitizedDisplayName(
        _ displayName: String?,
        fallbackEmail: String?
    ) -> String {
        let cleanedName = InputSanitizer.cleanSingleLine(displayName ?? "", maxLength: 60)
        if !cleanedName.isEmpty {
            return cleanedName
        }

        let emailPrefix = fallbackEmail?
            .split(separator: "@", maxSplits: 1)
            .first
            .map(String.init) ?? ""
        let cleanedEmailPrefix = InputSanitizer.cleanSingleLine(emailPrefix, maxLength: 60)
        if !cleanedEmailPrefix.isEmpty {
            return cleanedEmailPrefix
        }

        return "Body X"
    }
}
