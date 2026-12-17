import Foundation

nonisolated protocol RemoteSyncStore: Sendable {
    func fetchKeyBundle() async throws -> RemoteKeyBundle?
    func createKeyBundle(_ bundle: RemoteKeyBundle) async throws
    func pull(after cursor: Int64, limit: Int) async throws -> [RemoteRecord]
    func push(_ records: [RemoteRecord]) async throws
}

/// Accès aux tables `key_bundles` et `sync_records` via l'API REST de Supabase (PostgREST).
/// La sécurité repose sur la RLS : le jeton de l'utilisateur ne donne accès qu'à ses lignes.
nonisolated struct SupabaseSyncStore: RemoteSyncStore {
    let config: SupabaseConfig
    let userID: String
    let accessToken: @Sendable () async throws -> String
    var urlSession: URLSession = .shared

    func fetchKeyBundle() async throws -> RemoteKeyBundle? {
        let data = try await request("GET", "/rest/v1/key_bundles", query: "select=wrapped_key,kdf_salt&limit=1")
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let row = rows.first,
              let wrapped = (row["wrapped_key"] as? String).flatMap(Self.dataFromHex),
              let salt = (row["kdf_salt"] as? String).flatMap(Self.dataFromHex) else { return nil }
        return RemoteKeyBundle(wrappedKey: wrapped, salt: salt)
    }

    func createKeyBundle(_ bundle: RemoteKeyBundle) async throws {
        let body: [String: Any] = ["user_id": userID, "wrapped_key": Self.hex(bundle.wrappedKey),
                                   "kdf_salt": Self.hex(bundle.salt)]
        do { _ = try await request("POST", "/rest/v1/key_bundles", body: [body]) }
        catch SyncError.server { throw SyncError.keyBundleAlreadyExists }
    }

    func pull(after cursor: Int64, limit: Int) async throws -> [RemoteRecord] {
        let q = "select=record_id,kind,payload,modified_at,deleted,seq&seq=gt.\(cursor)&order=seq.asc&limit=\(limit)"
        let data = try await request("GET", "/rest/v1/sync_records", query: q)
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw SyncError.server }
        return rows.compactMap { row in
            guard let idString = row["record_id"] as? String, let id = UUID(uuidString: idString),
                  let kind = row["kind"] as? String,
                  let payload = (row["payload"] as? String).flatMap(Self.dataFromHex),
                  let modified = (row["modified_at"] as? String).flatMap(Self.parseDate),
                  let seq = (row["seq"] as? NSNumber)?.int64Value else { return nil }
            return RemoteRecord(recordID: id, kind: kind, payload: payload, modifiedAt: modified,
                                deleted: row["deleted"] as? Bool ?? false, seq: seq)
        }
    }

    func push(_ records: [RemoteRecord]) async throws {
        guard !records.isEmpty else { return }
        let rows: [[String: Any]] = records.map {
            ["user_id": userID, "record_id": $0.recordID.uuidString.lowercased(), "kind": $0.kind,
             "payload": Self.hex($0.payload), "modified_at": Self.formatDate($0.modifiedAt), "deleted": $0.deleted]
        }
        _ = try await request("POST", "/rest/v1/sync_records", query: "on_conflict=user_id,record_id",
                              body: rows, prefer: "resolution=merge-duplicates,return=minimal")
    }

    // MARK: Interne

    private func request(_ method: String, _ path: String, query: String? = nil,
                         body: [[String: Any]]? = nil, prefer: String? = nil) async throws -> Data {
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
        default: throw SyncError.server
        }
    }

    static func hex(_ data: Data) -> String { "\\x" + data.map { String(format: "%02x", $0) }.joined() }

    static func dataFromHex(_ string: String) -> Data? {
        var s = Substring(string)
        if s.hasPrefix("\\x") { s = s.dropFirst(2) }
        guard s.count % 2 == 0 else { return nil }
        var data = Data(capacity: s.count / 2)
        var index = s.startIndex
        while index < s.endIndex {
            let next = s.index(index, offsetBy: 2)
            guard let byte = UInt8(s[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    static func formatDate(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    static func parseDate(_ string: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: string) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: string)
    }
}
