import Foundation
import CryptoKit
import Testing
@testable import Body_X

/// Serveur factice en mémoire : se comporte comme la table `sync_records` (la version la plus récente gagne).
private actor FakeRemote: RemoteSyncStore {
    var records: [UUID: RemoteRecord] = [:]
    var seq: Int64 = 0
    var bundle: RemoteKeyBundle?

    func fetchKeyBundle() async throws -> RemoteKeyBundle? { bundle }
    func createKeyBundle(_ b: RemoteKeyBundle) async throws {
        if bundle != nil { throw SyncError.keyBundleAlreadyExists }
        bundle = b
    }
    func pull(after cursor: Int64, limit: Int) async throws -> [RemoteRecord] {
        Array(records.values.filter { $0.seq > cursor }.sorted { $0.seq < $1.seq }.prefix(limit))
    }
    func push(_ new: [RemoteRecord]) async throws {
        for var r in new {
            if let old = records[r.recordID], r.modifiedAt < old.modifiedAt { continue }
            seq += 1; r.seq = seq
            records[r.recordID] = r
        }
    }
    func rawPayloads() -> [Data] { records.values.map(\.payload) }
}

@Suite("Synchronisation chiffrée")
struct EncryptedSyncTests {
    private func encounter(_ name: String, id: UUID = UUID()) -> Encounter {
        Encounter(id: id, firstName: name, date: Date(timeIntervalSince1970: 1_700_000_000), gender: nil,
                  context: nil, city: "Paris", rating: 4, note: "note secrète", pinOnMap: false)
    }

    @Test("Code de récupération : aller-retour, tolérance de saisie, mauvais code")
    func recoveryCode() throws {
        let code = try JournalCrypto.generateRecoveryCode()
        #expect(code.count == 39)
        let key = JournalCrypto.generateJournalKey()
        let wrapped = try JournalCrypto.wrap(key, recoveryCode: code, userID: "ABC")
        let typed = code.lowercased().replacingOccurrences(of: "-", with: " ")
        let back = try JournalCrypto.unwrap(wrapped, recoveryCode: typed, userID: "abc")
        #expect(key.withUnsafeBytes { Data($0) } == back.withUnsafeBytes { Data($0) })
        #expect(throws: (any Error).self) {
            try JournalCrypto.unwrap(wrapped, recoveryCode: try JournalCrypto.generateRecoveryCode(), userID: "abc")
        }
        #expect(throws: (any Error).self) { try JournalCrypto.unwrap(wrapped, recoveryCode: code, userID: "autre") }
    }

    @Test("Un enregistrement chiffré est lié à son identifiant")
    func recordBinding() throws {
        let key = JournalCrypto.generateJournalKey()
        let id = UUID()
        let sealed = try JournalCrypto.seal(Data("x".utf8), recordID: id, kind: "encounter", key: key)
        #expect(try JournalCrypto.open(sealed, recordID: id, kind: "encounter", key: key) == Data("x".utf8))
        #expect(throws: (any Error).self) { try JournalCrypto.open(sealed, recordID: UUID(), kind: "encounter", key: key) }
        #expect(throws: (any Error).self) { try JournalCrypto.open(sealed, recordID: id, kind: "person", key: key) }
    }

    @Test("Le serveur ne voit jamais les données en clair")
    func serverSeesOnlyCiphertext() async throws {
        let remote = FakeRemote()
        let key = JournalCrypto.generateJournalKey()
        let snapshot = JournalSnapshot(persons: [], encounters: [encounter("Camille")])
        _ = try await SyncEngine(remote: remote).run(snapshot: snapshot, key: key, state: SyncState())
        for payload in await remote.rawPayloads() {
            let text = String(decoding: payload, as: UTF8.self)
            #expect(!text.contains("Camille"))
            #expect(!text.contains("secrète"))
        }
    }

    @Test("Deux appareils convergent : ajout, modification, suppression")
    func twoDevices() async throws {
        let remote = FakeRemote()
        let key = JournalCrypto.generateJournalKey()
        let engine = SyncEngine(remote: remote)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // Appareil A crée une rencontre.
        let id = UUID()
        var a = JournalSnapshot(persons: [], encounters: [encounter("Alex", id: id)])
        let outA = try await engine.run(snapshot: a, key: key, state: SyncState(), now: t0)
        #expect(outA.pushed == 1)

        // Appareil B (vide) la reçoit.
        let outB = try await engine.run(snapshot: JournalSnapshot(persons: [], encounters: []), key: key,
                                        state: SyncState(), now: t0.addingTimeInterval(1))
        #expect(outB.changes.encounters.map(\.firstName) == ["Alex"])
        #expect(outB.pushed == 0)

        // B modifie, A reçoit la modification.
        var edited = outB.changes.encounters[0]; edited.note = "modifiée"
        let b = JournalSnapshot(persons: [], encounters: [edited])
        let outB2 = try await engine.run(snapshot: b, key: key, state: outB.state, now: t0.addingTimeInterval(10))
        #expect(outB2.pushed == 1)
        let outA2 = try await engine.run(snapshot: a, key: key, state: outA.state, now: t0.addingTimeInterval(11))
        #expect(outA2.changes.encounters.first?.note == "modifiée")
        a = JournalSnapshot(persons: [], encounters: outA2.changes.encounters)

        // A supprime, B reçoit la suppression.
        let outA3 = try await engine.run(snapshot: JournalSnapshot(persons: [], encounters: []), key: key,
                                         state: outA2.state, now: t0.addingTimeInterval(20))
        #expect(outA3.pushed == 1)
        let outB3 = try await engine.run(snapshot: b, key: key, state: outB2.state, now: t0.addingTimeInterval(21))
        #expect(outB3.changes.deletedEncounterIDs == [id])
    }

    @Test("Aucun renvoi quand rien n'a changé")
    func idempotent() async throws {
        let remote = FakeRemote()
        let key = JournalCrypto.generateJournalKey()
        let engine = SyncEngine(remote: remote)
        let snapshot = JournalSnapshot(persons: [], encounters: [encounter("Sam")])
        let first = try await engine.run(snapshot: snapshot, key: key, state: SyncState())
        let second = try await engine.run(snapshot: snapshot, key: key, state: first.state)
        #expect(second.pushed == 0)
        #expect(second.changes.isEmpty)
    }

    @Test("Une mauvaise clé n'efface ni ne corrompt rien")
    func wrongKey() async throws {
        let remote = FakeRemote()
        let engine = SyncEngine(remote: remote)
        _ = try await engine.run(snapshot: JournalSnapshot(persons: [], encounters: [encounter("Lou")]),
                                 key: JournalCrypto.generateJournalKey(), state: SyncState())
        let out = try await engine.run(snapshot: JournalSnapshot(persons: [], encounters: []),
                                       key: JournalCrypto.generateJournalKey(), state: SyncState())
        #expect(out.undecryptable == 1)
        #expect(out.changes.isEmpty)
    }

    @Test("Une suppression en masse est bloquée, jamais envoyée ni appliquée sans confirmation")
    func massDeletionGuard() async throws {
        let remote = FakeRemote()
        let engine = SyncEngine(remote: remote)
        let key = JournalCrypto.generateJournalKey()
        let big = JournalSnapshot(persons: [], encounters: (0..<30).map { encounter("P\($0)") })
        let first = try await engine.run(snapshot: big, key: key, state: SyncState())
        let empty = JournalSnapshot(persons: [], encounters: [])
        await #expect(throws: SyncError.massDeletion(count: 30, fromServer: false)) {
            try await engine.run(snapshot: empty, key: key, state: first.state)
        }
        #expect(await remote.rawPayloads().count == 30)
        let allowed = try await engine.run(snapshot: empty, key: key, state: first.state, allowMassDeletion: true)
        #expect(allowed.pushed == 30)
        await #expect(throws: SyncError.massDeletion(count: 30, fromServer: true)) {
            try await engine.run(snapshot: big, key: key, state: first.state, now: Date().addingTimeInterval(100))
        }
    }
}
