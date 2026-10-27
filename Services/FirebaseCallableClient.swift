import Foundation
import FirebaseAuth
import FirebaseCore
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

enum FirebaseCallableError: Error, Equatable {
    case unauthenticated
    case missingProjectConfiguration
    case appCheckUnavailable
    case invalidResponse
    case rejected(String)
}

@MainActor
protocol FirebaseCallableClient: AnyObject {
    func call(_ functionName: String, payload: [String: Any]) async throws -> [String: Any]
}

@MainActor
final class FirebaseHTTPSCallableClient: FirebaseCallableClient {
    private let region: String
    private let session: URLSession

    init(region: String = "europe-west1", session: URLSession = .shared) {
        self.region = region
        self.session = session
    }

    func call(_ functionName: String, payload: [String: Any]) async throws -> [String: Any] {
        guard let user = Auth.auth().currentUser else {
            throw FirebaseCallableError.unauthenticated
        }
        guard let projectID = FirebaseApp.app()?.options.projectID,
              let url = FirebaseRuntimeConfiguration.callableURL(
                region: region,
                projectID: projectID,
                functionName: functionName
              ) else {
            throw FirebaseCallableError.missingProjectConfiguration
        }

        let token = try await user.getIDToken()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
#if canImport(FirebaseAppCheck)
        if !FirebaseRuntimeConfiguration.usesEmulators {
            let appCheckToken = try await AppCheck.appCheck().token(forcingRefresh: false)
            request.setValue(appCheckToken.token, forHTTPHeaderField: "X-Firebase-AppCheck")
        }
#else
        if !FirebaseRuntimeConfiguration.usesEmulators {
            throw FirebaseCallableError.appCheckUnavailable
        }
#endif
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": payload])

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FirebaseCallableError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let error = object["error"] as? [String: Any]
            throw FirebaseCallableError.rejected(error?["message"] as? String ?? "request-rejected")
        }

        return object["result"] as? [String: Any] ?? [:]
    }
}
