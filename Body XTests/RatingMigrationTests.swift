import Foundation
import Testing
@testable import Body_X

@Suite("Notes sur 10 et compatibilité avec les anciens journaux")
struct RatingMigrationTests {
    /// Une rencontre telle qu'enregistrée par une ancienne version : note sur 5, aucune clé « criteria ».
    private let legacyJSON = """
    {"id":"11111111-1111-1111-1111-111111111111","firstName":"Test","date":0,"city":"Paris",
     "rating":3.5,"note":"","pinOnMap":false,"tags":[],"greenFlags":[],"redFlags":[],
     "wouldMeetAgain":false,"photoDataBase64":"","customEmoji":"","customEmojiBackgroundHex":"#C084FC"}
    """

    @Test("Une ancienne rencontre se relit sans perte et sa note /5 s'affiche /10")
    func legacyRatingIsPreserved() throws {
        let encounter = try JSONDecoder().decode(Encounter.self, from: Data(legacyJSON.utf8))
        #expect(encounter.rating == 3.5)
        #expect(encounter.criteria == nil)
        #expect(RatingScale.formatted(encounter.rating) == "7")
    }

    @Test("La nouvelle rencontre garde ses critères après encodage")
    func criteriaRoundTrip() throws {
        var encounter = try JSONDecoder().decode(Encounter.self, from: Data(legacyJSON.utf8))
        encounter.criteria = ["beauty": 8, "feeling": 6.5]
        let data = try JSONEncoder().encode(encounter)
        let decoded = try JSONDecoder().decode(Encounter.self, from: data)
        #expect(decoded.criteria == ["beauty": 8, "feeling": 6.5])
        #expect(decoded.rating == 3.5)
    }

    @Test("Conversion /10 <-> stockage et moyenne")
    func conversions() {
        #expect(RatingScale.stored(fromTen: 7) == 3.5)
        #expect(RatingScale.stored(fromTen: 10) == 5)
        #expect(RatingScale.stored(fromTen: 0.5) == 0.25)
        #expect(RatingCriterion.storedRating(from: ["beauty": 8, "feeling": 6]) == 3.5)
        #expect(RatingCriterion.storedRating(from: ["overall": 9, "beauty": 2]) == 4.5)
        #expect(RatingCriterion.storedRating(from: [:]) == 0)
        #expect(RatingCriterion.average(of: ["overall": 9, "beauty": 8, "feeling": 6]) == 7)
    }

    @Test("Analyse d'une note en vrac")
    func noteParser() {
        let drafts = NoteParser.parse("2023\nLéa 12/03 Paris 8/10\nSarah\n")
        #expect(drafts.count == 2)
        #expect(drafts.first?.name == "Léa")
        #expect(drafts.first?.city == "Paris")
        #expect(drafts.first?.ratingTen == 8)
        #expect(drafts[1].name == "Sarah")
    }
}

@Suite("Relecture tolérante d'une ancienne rencontre")
struct LegacyEncounterDecodingTests {
    @Test("Une rencontre sans les champs récents (lieu précis, critères, flags) se relit avec les valeurs par défaut")
    func missingRecentFields() throws {
        let json = #"{"id":"22222222-2222-2222-2222-222222222222","firstName":"Test","date":0}"#
        let e = try JSONDecoder().decode(Encounter.self, from: Data(json.utf8))
        #expect(e.firstName == "Test")
        #expect(e.precisePlace == "")
        #expect(e.tags.isEmpty && e.greenFlags.isEmpty && e.redFlags.isEmpty)
        #expect(e.type == .body)
        #expect(e.rating == 0)
    }

    @Test("Un journal sans identifiant ou sans prénom reste refusé")
    func mandatoryFields() {
        let noName = #"{"id":"22222222-2222-2222-2222-222222222222","date":0}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Encounter.self, from: Data(noName.utf8)) }
    }
}
