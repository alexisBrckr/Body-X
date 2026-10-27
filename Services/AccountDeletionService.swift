import Foundation

enum AccountDeletionServiceError: Error, Equatable {
    case unauthenticated
    case missingProjectConfiguration
    case invalidResponse
    case serverRejected(String)
}

@MainActor
protocol AccountDeletionService: AnyObject {
    func deleteRemoteAccount(requestID: UUID) async throws
}

@MainActor
final class FirebaseAccountDeletionService: AccountDeletionService {
    private let callableClient: any FirebaseCallableClient

    init(callableClient: (any FirebaseCallableClient)? = nil) {
        self.callableClient = callableClient ?? FirebaseHTTPSCallableClient()
    }

    func deleteRemoteAccount(requestID: UUID) async throws {
        _ = try await callableClient.call(
            "deleteBodyXAccount",
            payload: ["requestID": requestID.uuidString.lowercased()]
        )
    }
}
