import Foundation
import Observation

@MainActor
@Observable
final class AccountDeletionViewModel {
    private let service: any AccountDeletionService

    private(set) var isDeleting = false
    private(set) var errorMessage: String?

    init(service: (any AccountDeletionService)? = nil) {
        self.service = service ?? FirebaseAccountDeletionService()
    }

    func deleteRemoteAccount() async -> Bool {
        guard !isDeleting else { return false }
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await service.deleteRemoteAccount(requestID: UUID())
            return true
        } catch FirebaseCallableError.rejected(let reason) where reason.contains("recent-authentication-required") {
            errorMessage = L10n.text(
                "Pour ta sécurité, reconnecte-toi puis relance immédiatement la suppression. Aucune donnée locale n’a été effacée.",
                "For your security, sign in again and immediately retry deletion. No local data was erased."
            )
            return false
        } catch FirebaseCallableError.appCheckUnavailable {
            errorMessage = L10n.text(
                "La protection App Check n’est pas disponible dans cette version de l’application. Aucune donnée n’a été supprimée.",
                "App Check protection is unavailable in this app build. No data was deleted."
            )
            return false
        } catch {
            errorMessage = L10n.text(
                "La suppression distante n’a pas été terminée. Aucune donnée locale n’a été effacée. Tu peux réessayer.",
                "Remote deletion did not finish. No local data was erased. You can try again."
            )
            return false
        }
    }
}
