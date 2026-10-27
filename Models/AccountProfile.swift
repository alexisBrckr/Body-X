import Foundation

struct AuthenticatedAccount: Equatable, Sendable {
    let uid: String
    let email: String?
    let displayName: String?
    let photoURL: URL?
    let isEmailVerified: Bool
    let providerIDs: Set<String>

    var usesGoogle: Bool {
        providerIDs.contains("google.com")
    }
}

struct AccountProfile: Identifiable, Equatable, Sendable {
    var id: String { uid }

    let uid: String
    let displayName: String
    let photoURL: URL?
    let createdAt: Date
}

enum AccountSessionState: Equatable {
    case loading
    case signedOut
    case signedIn(AuthenticatedAccount)
}
