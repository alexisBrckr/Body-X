import Foundation
import Testing
@testable import Body_X

@Suite("Partage de la carte et des droits par ami")
struct SharedMapTests {
    @Test("Un point partagé ne contient que position, type, mois et ville")
    func pointKeysAreLimited() {
        let point = SharedMapPoint(latitude: 48.8566123456, longitude: 2.3522, types: [.body, .kiss],
                                   month: "2026-11", city: "Paris")
        #expect(Set(point.json.keys) == ["lat", "lon", "t", "m", "c"])
    }

    @Test("Un point lu sur le serveur est relu à l'identique, un type inconnu est ignoré")
    func pointRoundTrip() {
        let point = SharedMapPoint(latitude: 45.75, longitude: 4.85, types: [.preli], month: "2026-01", city: "Lyon")
        #expect(SharedMapPoint(json: point.json) == point)
        #expect(SharedMapPoint(json: ["lat": 1, "lon": 2, "t": ["inconnu"]]) == nil)
    }

    @Test("Aucun droit par défaut : un réglage vide ne partage rien")
    func emptyGrant() {
        var grant = ShareGrant()
        #expect(grant.isEmpty)
        grant.map = true
        #expect(!grant.isEmpty)
    }
}
