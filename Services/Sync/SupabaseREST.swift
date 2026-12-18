import Foundation

/// Appels à l'API REST de Supabase (PostgREST) avec le jeton de l'utilisateur.
/// La sécurité repose sur la RLS : le jeton ne donne accès qu'à ce que les politiques autorisent.
nonisolated struct SupabaseREST: Sendable {
    let config: SupabaseConfig
    let accessToken: @Sendable () async throws -> String
    var urlSession: URLSession = .shared

    func request(_ method: String, _ path: String, query: String? = nil,
                 body: Any? = nil, prefer: String? = nil) async throws -> Data {
        var components = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = query
        guard let url = components?.url else { throw SyncError.server }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let data: Data, response: URLResponse
        do { (data, response) = try await urlSession.data(for: req) } catch { throw SyncError.network }
        guard let http = response as? HTTPURLResponse else { throw SyncError.server }
        switch http.statusCode {
        case 200..<300: return data
        case 401, 403: throw SyncError.unauthorized
        case 409: throw SyncError.conflict
        default: throw SyncError.server
        }
    }

    func rows(_ method: String, _ path: String, query: String? = nil, body: Any? = nil) async throws -> [[String: Any]] {
        let data = try await request(method, path, query: query, body: body)
        guard !data.isEmpty else { return [] }
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw SyncError.server }
        return rows
    }
}
