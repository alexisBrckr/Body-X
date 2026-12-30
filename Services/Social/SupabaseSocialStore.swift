import Foundation

nonisolated struct SupabaseSocialStore: SocialStore {
    let rest: SupabaseREST

    private func uuid(_ value: Any?) -> UUID? { (value as? String).flatMap(UUID.init(uuidString:)) }

    private func profile(_ row: [String: Any]) -> SocialProfile? {
        guard let id = uuid(row["user_id"]), let username = row["username"] as? String else { return nil }
        return SocialProfile(userID: id, username: username, displayName: row["display_name"] as? String ?? "",
                             avatar: (row["avatar"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                             bio: (row["bio"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    func myProfile(userID: UUID) async throws -> SocialProfile? {
        let rows = try await rest.rows("GET", "/rest/v1/profiles",
                                       query: "select=user_id,username,display_name,avatar,bio&user_id=eq.\(userID.uuidString.lowercased())")
        return rows.first.flatMap(profile)
    }

    func createProfile(userID: UUID, username: String, displayName: String) async throws {
        do {
            _ = try await rest.request("POST", "/rest/v1/profiles",
                                       body: [["user_id": userID.uuidString.lowercased(),
                                               "username": username, "display_name": displayName]])
        } catch SyncError.conflict { throw SocialError.usernameTaken }
        catch SyncError.server { throw SocialError.usernameInvalid }
    }

    func updateProfile(userID: UUID, displayName: String, avatar: String?, bio: String?) async throws {
        _ = try await rest.request("PATCH", "/rest/v1/profiles",
                                   query: "user_id=eq.\(userID.uuidString.lowercased())",
                                   body: ["display_name": displayName as Any, "avatar": (avatar as Any?) ?? NSNull(),
                                          "bio": (bio as Any?) ?? NSNull()] as [String: Any])
    }

    func relations(userID: UUID) async throws -> (following: [FollowRelation], followers: [FollowRelation]) {
        let me = userID.uuidString.lowercased()
        let rows = try await rest.rows("GET", "/rest/v1/follows",
                                       query: "select=follower_id,followee_id,status&or=(follower_id.eq.\(me),followee_id.eq.\(me))")
        let others = Set(rows.compactMap { row -> UUID? in
            guard let a = uuid(row["follower_id"]), let b = uuid(row["followee_id"]) else { return nil }
            return a == userID ? b : a
        })
        var profiles: [UUID: SocialProfile] = [:]
        if !others.isEmpty {
            let list = others.map { $0.uuidString.lowercased() }.joined(separator: ",")
            for row in try await rest.rows("GET", "/rest/v1/profiles",
                                           query: "select=user_id,username,display_name,avatar,bio&user_id=in.(\(list))") {
                if let p = profile(row) { profiles[p.userID] = p }
            }
        }
        var following: [FollowRelation] = [], followers: [FollowRelation] = []
        for row in rows {
            guard let a = uuid(row["follower_id"]), let b = uuid(row["followee_id"]),
                  let status = (row["status"] as? String).flatMap(FollowStatus.init(rawValue:)) else { continue }
            if a == userID, let p = profiles[b] { following.append(.init(profile: p, status: status)) }
            if b == userID, let p = profiles[a] { followers.append(.init(profile: p, status: status)) }
        }
        return (following.sorted { $0.profile.username < $1.profile.username },
                followers.sorted { $0.profile.username < $1.profile.username })
    }

    func search(prefix: String) async throws -> [SocialProfile] {
        let data = try await rest.request("POST", "/rest/v1/rpc/search_profiles", body: ["prefix": prefix])
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap(profile)
    }

    func follow(me: UUID, target: UUID) async throws {
        do {
            _ = try await rest.request("POST", "/rest/v1/follows",
                                       body: [["follower_id": me.uuidString.lowercased(),
                                               "followee_id": target.uuidString.lowercased()]])
        } catch SyncError.server {
            // Le serveur refuse au-delà de 50 demandes en attente ou de 20 par heure.
            throw SocialError.tooManyRequests
        }
    }

    func accept(me: UUID, follower: UUID) async throws {
        _ = try await rest.request("PATCH", "/rest/v1/follows",
                                   query: "follower_id=eq.\(follower.uuidString.lowercased())&followee_id=eq.\(me.uuidString.lowercased())",
                                   body: ["status": "accepted"])
    }

    func removeRelation(me: UUID, other: UUID) async throws {
        let m = me.uuidString.lowercased(), o = other.uuidString.lowercased()
        _ = try await rest.request("DELETE", "/rest/v1/follows",
                                   query: "or=(and(follower_id.eq.\(m),followee_id.eq.\(o)),and(follower_id.eq.\(o),followee_id.eq.\(m)))")
    }

    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    func stats(of userIDs: [UUID]) async throws -> [UUID: SharedStats] {
        guard !userIDs.isEmpty else { return [:] }
        let list = userIDs.map { $0.uuidString.lowercased() }
        var out: [UUID: SharedStats] = [:]
        // Le serveur ne rend que ce que chaque personne a choisi de partager avec moi.
        for row in try await rest.rows("POST", "/rest/v1/rpc/friend_stats", body: ["ids": list]) {
            guard let id = uuid(row["user_id"]) else { continue }
            var stats = SharedStats(json: row["stats"] as? [String: Any] ?? [:])
            stats.updatedAt = Self.date(row["updated_at"] as? String)
            stats.hasMap = row["has_map"] as? Bool ?? false
            out[id] = stats
        }
        return out
    }

    func publish(_ stats: SharedStats?, userID: UUID) async throws {
        let id = userID.uuidString.lowercased()
        guard let stats else {
            _ = try await rest.request("DELETE", "/rest/v1/shared_stats", query: "user_id=eq.\(id)")
            return
        }
        _ = try await rest.request("POST", "/rest/v1/shared_stats", query: "on_conflict=user_id",
                                   body: [["user_id": id, "stats": stats.json]],
                                   prefer: "resolution=merge-duplicates,return=minimal")
    }

    func grants(owner: UUID) async throws -> [UUID: ShareGrant] {
        var out: [UUID: ShareGrant] = [:]
        for row in try await rest.rows("GET", "/rest/v1/share_grants",
                                       query: "select=viewer_id,stats,map&owner_id=eq.\(owner.uuidString.lowercased())") {
            guard let viewer = uuid(row["viewer_id"]) else { continue }
            let keys = (row["stats"] as? [String] ?? []).compactMap(StatKey.init(rawValue:))
            out[viewer] = ShareGrant(stats: Set(keys), map: row["map"] as? Bool ?? false)
        }
        return out
    }

    func setGrant(owner: UUID, viewer: UUID, grant: ShareGrant) async throws {
        let o = owner.uuidString.lowercased(), v = viewer.uuidString.lowercased()
        if grant.isEmpty {
            _ = try await rest.request("DELETE", "/rest/v1/share_grants", query: "owner_id=eq.\(o)&viewer_id=eq.\(v)")
            return
        }
        _ = try await rest.request("POST", "/rest/v1/share_grants", query: "on_conflict=owner_id,viewer_id",
                                   body: [["owner_id": o, "viewer_id": v,
                                           "stats": grant.stats.map(\.rawValue).sorted(), "map": grant.map]],
                                   prefer: "resolution=merge-duplicates,return=minimal")
    }

    func publishMap(_ points: [SharedMapPoint]?, owner: UUID) async throws {
        let id = owner.uuidString.lowercased()
        guard let points else {
            _ = try await rest.request("DELETE", "/rest/v1/shared_map", query: "owner_id=eq.\(id)")
            return
        }
        _ = try await rest.request("POST", "/rest/v1/shared_map", query: "on_conflict=owner_id",
                                   body: [["owner_id": id, "points": points.map(\.json)]],
                                   prefer: "resolution=merge-duplicates,return=minimal")
    }

    func friendMap(of owner: UUID) async throws -> SharedMap? {
        let rows = try await rest.rows("POST", "/rest/v1/rpc/friend_map", body: ["target": owner.uuidString.lowercased()])
        guard let row = rows.first, let raw = row["points"] as? [[String: Any]] else { return nil }
        return SharedMap(points: raw.compactMap(SharedMapPoint.init(json:)), updatedAt: Self.date(row["updated_at"] as? String))
    }

    func block(target: UUID) async throws {
        _ = try await rest.request("POST", "/rest/v1/rpc/block_user", body: ["target": target.uuidString.lowercased()])
    }

    func unblock(me: UUID, target: UUID) async throws {
        _ = try await rest.request("DELETE", "/rest/v1/blocks",
                                   query: "blocker_id=eq.\(me.uuidString.lowercased())&blocked_id=eq.\(target.uuidString.lowercased())")
    }

    func blockedIDs(me: UUID) async throws -> [UUID] {
        try await rest.rows("GET", "/rest/v1/blocks", query: "select=blocked_id&blocker_id=eq.\(me.uuidString.lowercased())")
            .compactMap { uuid($0["blocked_id"]) }
    }

    func report(me: UUID, target: UUID, reason: ReportReason) async throws {
        do {
            _ = try await rest.request("POST", "/rest/v1/reports",
                                       body: [["reporter_id": me.uuidString.lowercased(),
                                               "reported_id": target.uuidString.lowercased(),
                                               "reason": reason.rawValue]],
                                       prefer: "return=minimal")
        } catch SyncError.server {
            // Limite de 10 signalements par jour.
            throw SocialError.tooManyRequests
        }
    }
}
