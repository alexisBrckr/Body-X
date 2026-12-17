import Foundation

/// Identité d'un compte. Ne contient jamais de données du journal.
nonisolated struct AccountInfo: Equatable, Sendable {
    let uid: String
    let email: String?
    let providers: Set<String>
    let isEmailVerified: Bool
}

/// État de session exposé à l'interface.
/// `.pendingLink` : connexion réussie, mais le journal local n'est pas encore
/// rattaché à ce compte. Tant que l'utilisateur n'a pas confirmé, aucune donnée
/// de compte n'est considérée comme active.
nonisolated enum SessionState: Equatable {
    case unknown
    case signedOut
    case pendingLink(AccountInfo)
    case signedIn(AccountInfo)

    var account: AccountInfo? {
        if case .signedIn(let account) = self { return account }
        return nil
    }
}

nonisolated enum AccountError: Error, Equatable {
    /// Le journal de cet appareil appartient déjà à un autre compte : on refuse de mélanger.
    case journalLinkedToAnotherAccount
    case invalidCredentials
    case emailAlreadyInUse
    case weakPassword
    /// Compte créé, mais l'e-mail doit être confirmé avant la première connexion.
    case emailConfirmationRequired
    case network
    case cancelled
    case unknown
}
