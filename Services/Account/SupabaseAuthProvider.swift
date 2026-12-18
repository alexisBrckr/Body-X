import Foundation
import Security
import CryptoKit

/// Adaptateur Supabase Auth (GoTrue) via l'API REST, sans dépendance externe.
/// Ne manipule que l'identité : aucune donnée du journal ne passe ici.
actor SupabaseAuthProvider: AuthProvider {
    private let config: SupabaseConfig
    private let urlSession: URLSession
    private let sessionStore: AuthSessionStore
    private var continuation: AsyncStream<AccountInfo?>.Continuation?
    private let changes: AsyncStream<AccountInfo?>

    init(config: SupabaseConfig,
         urlSession: URLSession = .shared,
         sessionStore: AuthSessionStore = KeychainAuthSessionStore()) {
        self.config = config
        self.urlSession = urlSession
        self.sessionStore = sessionStore
        var captured: AsyncStream<AccountInfo?>.Continuation?
        self.changes = AsyncStream { captured = $0 }
        self.continuation = captured
        // Renouvellement du jeton en arrière-plan : n'empêche jamais l'ouverture du journal.
        Task { [self] in await refreshIfNeeded() }
    }

    // MARK: - AuthProvider

    func restoredAccount() async -> AccountInfo? {
        sessionStore.load()?.account
    }

    nonisolated func accountChanges() -> AsyncStream<AccountInfo?> { changes }

    func signIn(email: String, password: String) async throws -> AccountInfo {
        let session: StoredSession = try await tokenRequest(
            grant: "password", body: ["email": email, "password": password])
        return try persist(session)
    }

    func createAccount(email: String, password: String) async throws -> AccountInfo {
        let data = try await send(path: "/auth/v1/signup", body: ["email": email, "password": password])
        // Avec confirmation d'e-mail activée, aucune session n'est renvoyée.
        guard let session = try? Self.decoder.decode(StoredSession.self, from: data) else {
            throw AccountError.emailConfirmationRequired
        }
        return try persist(session)
    }

    func signInWithApple(idToken: String, nonce: String) async throws -> AccountInfo {
        let session: StoredSession = try await tokenRequest(
            grant: "id_token", body: ["provider": "apple", "id_token": idToken, "nonce": nonce])
        return try persist(session)
    }

    func signInWithOAuth(provider: String, redirectURL: URL,
                         authenticate: @MainActor (URL) async throws -> URL) async throws -> AccountInfo {
        let verifier = OAuthPKCE.randomVerifier()
        var components = URLComponents(url: config.url.appendingPathComponent("/auth/v1/authorize"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "provider", value: provider),
            URLQueryItem(name: "redirect_to", value: redirectURL.absoluteString),
            URLQueryItem(name: "code_challenge", value: OAuthPKCE.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
        ]
        // Google réutilise sinon silencieusement le dernier compte ouvert dans Safari : on force le choix du compte.
        if provider == "google" { components?.queryItems?.append(URLQueryItem(name: "prompt", value: "select_account")) }
        guard let authorizeURL = components?.url else { throw AccountError.unknown }
        let callback = try await authenticate(authorizeURL)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AccountError.unknown
        }
        let session: StoredSession = try await tokenRequest(
            grant: "pkce", body: ["auth_code": code, "code_verifier": verifier])
        return try persist(session)
    }

    func accessToken() async throws -> String {
        await refreshIfNeeded()
        guard let token = sessionStore.load()?.accessToken else { throw AccountError.invalidCredentials }
        return token
    }

    func deleteAccount() async throws {
        let token = try await accessToken()
        _ = try await send(path: "/rest/v1/rpc/delete_my_account", body: [:], bearer: token)
        sessionStore.clear()
    }

    func sendPasswordReset(email: String) async throws {
        _ = try await send(path: "/auth/v1/recover", body: ["email": email])
    }

    func signOut() async throws {
        let stored = sessionStore.load()
        sessionStore.clear()
        if let token = stored?.accessToken {
            // Meilleur effort : la session locale est déjà effacée.
            _ = try? await send(path: "/auth/v1/logout", query: "scope=local", body: [:], bearer: token)
        }
    }

    /// Renouvelle le jeton s'il expire bientôt. Hors ligne : on garde la session.
    /// Jeton refusé : la session est supprimée et la déconnexion est notifiée.
    func refreshIfNeeded() async {
        guard let stored = sessionStore.load(), stored.expiresAt < Date().addingTimeInterval(60) else { return }
        do {
            let session: StoredSession = try await tokenRequest(
                grant: "refresh_token", body: ["refresh_token": stored.refreshToken])
            _ = try persist(session)
        } catch AccountError.network {
            return
        } catch {
            sessionStore.clear()
            continuation?.yield(nil)
        }
    }

    // MARK: - Interne

    private func persist(_ session: StoredSession) throws -> AccountInfo {
        try sessionStore.save(session)
        return session.account
    }

    private func tokenRequest(grant: String, body: [String: String]) async throws -> StoredSession {
        let data = try await send(path: "/auth/v1/token", query: "grant_type=\(grant)", body: body)
        do { return try Self.decoder.decode(StoredSession.self, from: data) }
        catch { throw AccountError.unknown }
    }

    private func send(path: String, query: String? = nil, body: [String: String],
                      bearer: String? = nil) async throws -> Data {
        var components = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.query = query
        guard let url = components?.url else { throw AccountError.unknown }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(bearer ?? config.publishableKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data, response: URLResponse
        do { (data, response) = try await urlSession.data(for: request) }
        catch { throw AccountError.network }
        guard let http = response as? HTTPURLResponse else { throw AccountError.unknown }
        guard (200..<300).contains(http.statusCode) else { throw Self.mapError(status: http.statusCode, data: data) }
        return data
    }

    nonisolated static func mapError(status: Int, data: Data) -> AccountError {
        nonisolated struct Body: Decodable { let error_code: String? }
        let code = (try? JSONDecoder().decode(Body.self, from: data))?.error_code
        switch code {
        case "invalid_credentials": return .invalidCredentials
        case "user_already_exists", "email_exists": return .emailAlreadyInUse
        case "weak_password": return .weakPassword
        case "email_not_confirmed": return .emailConfirmationRequired
        default: return status == 401 ? .invalidCredentials : .unknown
        }
    }

    private nonisolated static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
}

// MARK: - Session persistée

nonisolated struct StoredSession: Codable, Equatable {
    nonisolated struct User: Codable, Equatable {
        nonisolated struct AppMetadata: Codable, Equatable { var providers: [String]? }
        let id: String
        let email: String?
        let emailConfirmedAt: String?
        let appMetadata: AppMetadata?
    }

    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let user: User

    var account: AccountInfo {
        AccountInfo(uid: user.id.lowercased(), email: user.email,
                    providers: Set(user.appMetadata?.providers ?? []),
                    isEmailVerified: user.emailConfirmedAt != nil)
    }

    private enum CodingKeys: String, CodingKey { case accessToken, refreshToken, expiresAt, expiresIn, user }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decode(String.self, forKey: .accessToken)
        refreshToken = try c.decode(String.self, forKey: .refreshToken)
        user = try c.decode(User.self, forKey: .user)
        // `expires_at` : secondes epoch (serveur et stockage local) ; sinon `expires_in`.
        if let epoch = try? c.decode(Double.self, forKey: .expiresAt) {
            expiresAt = Date(timeIntervalSince1970: epoch)
        } else if let seconds = try? c.decode(Double.self, forKey: .expiresIn) {
            expiresAt = Date().addingTimeInterval(seconds)
        } else {
            expiresAt = Date()
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(accessToken, forKey: .accessToken)
        try c.encode(refreshToken, forKey: .refreshToken)
        try c.encode(expiresAt.timeIntervalSince1970, forKey: .expiresAt)
        try c.encode(user, forKey: .user)
    }
}

nonisolated protocol AuthSessionStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession) throws
    func clear()
}

/// Session stockée dans le Keychain de l'appareil uniquement (jamais synchronisée iCloud).
nonisolated struct KeychainAuthSessionStore: AuthSessionStore {
    struct KeychainError: Error { let status: OSStatus }
    private let service = "com.bodyx.account"
    private let account = "auth.session"

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func load() -> StoredSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    func save(_ session: StoredSession) throws {
        clear()
        var query = baseQuery
        query[kSecValueData as String] = try JSONEncoder().encode(session)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func clear() { SecItemDelete(baseQuery as CFDictionary) }
}

// MARK: - PKCE

nonisolated enum OAuthPKCE {
    static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = Array((UUID().uuidString + UUID().uuidString + UUID().uuidString).utf8.prefix(48))
        }
        return base64URL(Data(bytes))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
