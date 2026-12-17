import Foundation
import CryptoKit

/// Un tour de synchronisation : détecte les changements locaux, les envoie chiffrés,
/// puis reçoit et déchiffre ceux des autres appareils. Règle de conflit : la version
/// la plus récente d'un enregistrement gagne.
nonisolated struct SyncEngine: Sendable {
    let remote: RemoteSyncStore
    var pageSize = 200
    var pushBatchSize = 50

    struct Outcome: Sendable {
        var state: SyncState
        var changes: JournalChanges
        var pushed: Int
        var undecryptable: Int
    }

    /// Au-delà de ce seuil (en nombre ET en proportion), des suppressions groupées ne sont jamais
    /// envoyées ni appliquées sans confirmation explicite de l'utilisateur.
    static let massDeletionMinimum = 5
    static let massDeletionRatio = 0.2

    static func isMassDeletion(_ count: Int, among total: Int) -> Bool {
        count > massDeletionMinimum && Double(count) > Double(total) * massDeletionRatio
    }

    func run(snapshot: JournalSnapshot, key: SymmetricKey, state initial: SyncState,
             now: Date = Date(), allowMassDeletion: Bool = false) async throws -> Outcome {
        let now = Date(timeIntervalSince1970: (now.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
        var state = initial

        // 1. Changements locaux depuis la dernière synchro.
        var outgoing: [RemoteRecord] = []
        var seen = Set<String>()
        func consider<T: Encodable>(_ value: T, id: UUID, kind: String) throws {
            let id = id.uuidString.lowercased()
            seen.insert(id)
            let hash = SyncCodec.hash(value)
            if let entry = state.records[id], entry.hash == hash, !entry.deleted { return }
            outgoing.append(RemoteRecord(recordID: UUID(uuidString: id)!, kind: kind,
                                         payload: try JournalCrypto.seal(SyncCodec.encode(value),
                                                                         recordID: UUID(uuidString: id)!,
                                                                         kind: kind, key: key),
                                         modifiedAt: now, deleted: false))
            state.records[id] = .init(hash: hash, modifiedAt: now, kind: kind)
        }
        for person in snapshot.persons { try consider(person, id: person.id, kind: "person") }
        for encounter in snapshot.encounters { try consider(encounter, id: encounter.id, kind: "encounter") }

        for (id, entry) in state.records where !seen.contains(id) && !entry.deleted {
            let uuid = UUID(uuidString: id)!
            outgoing.append(RemoteRecord(recordID: uuid, kind: entry.kind,
                                         payload: try JournalCrypto.seal(Data("{}".utf8), recordID: uuid,
                                                                         kind: entry.kind, key: key),
                                         modifiedAt: now, deleted: true))
            state.records[id] = .init(hash: "", modifiedAt: now, kind: entry.kind, deleted: true)
        }

        let tombstones = outgoing.filter(\.deleted).count
        let knownLive = initial.records.values.filter { !$0.deleted }.count
        if !allowMassDeletion, Self.isMassDeletion(tombstones, among: knownLive) {
            throw SyncError.massDeletion(count: tombstones, fromServer: false)
        }

        // 2. Envoi.
        var index = 0
        while index < outgoing.count {
            let end = min(index + pushBatchSize, outgoing.count)
            try await remote.push(Array(outgoing[index..<end]))
            index = end
        }

        // 3. Réception.
        var changes = JournalChanges()
        var undecryptable = 0
        let localIDs = Set(snapshot.persons.map(\.id) + snapshot.encounters.map(\.id))
        var cursor = state.cursor
        while true {
            let page = try await remote.pull(after: cursor, limit: pageSize)
            if page.isEmpty { break }
            for record in page {
                cursor = max(cursor, record.seq)
                let id = record.recordID.uuidString.lowercased()
                if let known = state.records[id], known.modifiedAt >= record.modifiedAt { continue }
                do {
                    let plain = try JournalCrypto.open(record.payload, recordID: record.recordID,
                                                       kind: record.kind, key: key)
                    if record.deleted {
                        // Une suppression ne compte que si l'élément existe ici : sinon il n'y a rien à effacer.
                        if localIDs.contains(record.recordID) {
                            if record.kind == "person" { changes.deletedPersonIDs.insert(record.recordID) }
                            else { changes.deletedEncounterIDs.insert(record.recordID) }
                        }
                        state.records[id] = .init(hash: "", modifiedAt: record.modifiedAt,
                                                  kind: record.kind, deleted: true)
                    } else if record.kind == "person" {
                        let person = try SyncCodec.decode(Person.self, from: plain)
                        changes.persons.append(person)
                        state.records[id] = .init(hash: SyncCodec.hash(person), modifiedAt: record.modifiedAt, kind: "person")
                    } else {
                        let encounter = try SyncCodec.decode(Encounter.self, from: plain)
                        changes.encounters.append(encounter)
                        state.records[id] = .init(hash: SyncCodec.hash(encounter), modifiedAt: record.modifiedAt, kind: "encounter")
                    }
                } catch {
                    undecryptable += 1
                }
            }
            if page.count < pageSize { break }
        }
        let remoteDeletions = changes.deletedPersonIDs.count + changes.deletedEncounterIDs.count
        let localLive = snapshot.persons.count + snapshot.encounters.count
        if !allowMassDeletion, Self.isMassDeletion(remoteDeletions, among: localLive) {
            throw SyncError.massDeletion(count: remoteDeletions, fromServer: true)
        }
        state.cursor = cursor
        return Outcome(state: state, changes: changes, pushed: outgoing.count, undecryptable: undecryptable)
    }

    /// Après application au journal, aligne les empreintes sur ce que le journal contient
    /// réellement (il peut normaliser légèrement les données) pour éviter un renvoi inutile.
    static func reconcile(_ state: SyncState, applied changes: JournalChanges, snapshot: JournalSnapshot) -> SyncState {
        var state = state
        for person in changes.persons where snapshot.persons.contains(where: { $0.id == person.id }) {
            let id = person.id.uuidString.lowercased()
            if let p = snapshot.persons.first(where: { $0.id == person.id }) { state.records[id]?.hash = SyncCodec.hash(p) }
        }
        for encounter in changes.encounters {
            let id = encounter.id.uuidString.lowercased()
            if let e = snapshot.encounters.first(where: { $0.id == encounter.id }) { state.records[id]?.hash = SyncCodec.hash(e) }
        }
        return state
    }
}
