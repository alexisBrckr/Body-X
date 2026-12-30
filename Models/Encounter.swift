import Foundation
import MapKit

enum Gender: String, Codable {
    case male      = "Homme"
    case female    = "Femme"
    case nonBinary = "Non-binaire"
    case other     = "Autre"
    
    static var selectableCases: [Gender] { [.male, .female, .nonBinary] }

    var icon: String {
        switch self {
        case .male: return "♂"; case .female: return "♀"
        case .nonBinary: return "⚧"; case .other: return "?"
        }
    }
}

enum EncounterContext: String, CaseIterable, Codable {
    case app     = "App de rencontre"
    case party   = "Soirée"
    case friends = "Amis communs"
    case travel  = "Voyage"
    case work    = "Travail"
    case bar     = "Bar / Club"
    case other   = "Autre"

    var icon: String {
        switch self {
        case .app: return "iphone"
        case .party: return "music.note"
        case .friends: return "person.2.fill"
        case .travel: return "airplane"
        case .work: return "briefcase.fill"
        case .bar: return "wineglass.fill"
        case .other: return "ellipsis.circle"
        }
    }
}

enum EncounterOutcome: String, CaseIterable, Codable {
    case excellent = "Excellent"
    case good = "Bien"
    case neutral = "Moyen"
    case bad = "Pas top"

    var icon: String {
        switch self {
        case .excellent: return "sparkles"
        case .good: return "hand.thumbsup.fill"
        case .neutral: return "minus.circle.fill"
        case .bad: return "hand.thumbsdown.fill"
        }
    }
}

enum EncounterType: String, CaseIterable, Codable {
    case body = "Bodycount"
    case preli = "Prelicount"
    case kiss = "Kisscount"

    var icon: String {
        switch self {
        case .body: return "flame.fill"
        case .kiss: return "heart.circle.fill"
        case .preli: return "sparkles"
        }
    }
    
    var emoji: String {
        switch self {
        case .body: return "🔥"
        case .kiss: return "😘"
        case .preli: return "✨"
        }
    }
}

struct Encounter: Identifiable, Codable {
    var id: UUID = UUID()
    var personId: UUID? = nil
    var firstName: String
    var age: Int? = nil
    var date: Date
    var gender: Gender?
    var context: EncounterContext?
    var city: String
    var rating: Double
    /// Notes par critère sur 10 (clés de `RatingCriterion`). Absent sur les anciennes rencontres.
    var criteria: [String: Double]? = nil
    var note: String
    var pinOnMap: Bool
    var precisePlace: String = ""
    var outcome: EncounterOutcome? = nil
    var wouldMeetAgain: Bool = false
    var type: EncounterType? = .body
    var types: [EncounterType]? = nil
    var tags: [String] = []
    var greenFlags: [String] = []
    var redFlags: [String] = []
    var latitude: Double?
    var longitude: Double?
    var photoDataBase64: String = ""
    var customEmoji: String = ""
    var customEmojiBackgroundHex: String = "#C084FC"

    var initials: String {
        let parts = firstName.split(separator: " ")
        if parts.count >= 2 { return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased() }
        return String(firstName.prefix(2)).uppercased()
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let lat = latitude, let lon = longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var daysAgo: String {
        let d = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if d == 0 { return L10n.text("Aujourd'hui", "Today") }
        if d == 1 { return L10n.text("Hier", "Yesterday") }
        if d < 30  { return L10n.text("Il y a \(d) jours", "\(d) days ago") }
        if d < 365 { return L10n.text("Il y a \(d/30) mois", "\(d/30) months ago") }
        return L10n.text("Il y a \(d/365) an\(d/365 > 1 ? "s" : "")", "\(d/365) year\(d/365 > 1 ? "s" : "") ago")
    }

    var formattedDate: String {
        L10n.date(date)
    }

    var encounterTypes: [EncounterType] {
        let selectedTypes: [EncounterType]
        if let types, !types.isEmpty {
            selectedTypes = types
        } else if let type {
            selectedTypes = [type]
        } else {
            selectedTypes = [.body]
        }

        let orderedTypes = EncounterType.allCases.filter { selectedTypes.contains($0) }
        return orderedTypes.isEmpty ? [.body] : orderedTypes
    }

    var primaryType: EncounterType {
        encounterTypes.first ?? .body
    }

    func hasType(_ type: EncounterType) -> Bool {
        encounterTypes.contains(type)
    }

    var yearString: String {
        let f = DateFormatter(); f.dateFormat = "yyyy"; return f.string(from: date)
    }

}

// MARK: - Relecture tolérante des anciens journaux

extension Encounter {
    /// Les champs ajoutés au fil des versions (lieu précis, critères, flags…) peuvent manquer dans un journal
    /// enregistré par une ancienne version : on les relit avec leur valeur par défaut au lieu de refuser
    /// tout le journal. Seuls l'identifiant, le prénom et la date restent obligatoires.
    /// Défini ici (et non dans le type) pour conserver l'initialiseur membre à membre ; l'encodage ne change pas.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        personId = try c.decodeIfPresent(UUID.self, forKey: .personId)
        firstName = try c.decode(String.self, forKey: .firstName)
        age = try c.decodeIfPresent(Int.self, forKey: .age)
        date = try c.decode(Date.self, forKey: .date)
        gender = try c.decodeIfPresent(Gender.self, forKey: .gender)
        context = try c.decodeIfPresent(EncounterContext.self, forKey: .context)
        city = try c.decodeIfPresent(String.self, forKey: .city) ?? ""
        rating = try c.decodeIfPresent(Double.self, forKey: .rating) ?? 0
        criteria = try c.decodeIfPresent([String: Double].self, forKey: .criteria)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        pinOnMap = try c.decodeIfPresent(Bool.self, forKey: .pinOnMap) ?? false
        precisePlace = try c.decodeIfPresent(String.self, forKey: .precisePlace) ?? ""
        outcome = try c.decodeIfPresent(EncounterOutcome.self, forKey: .outcome)
        wouldMeetAgain = try c.decodeIfPresent(Bool.self, forKey: .wouldMeetAgain) ?? false
        type = try c.contains(.type) ? c.decodeIfPresent(EncounterType.self, forKey: .type) : .body
        types = try c.decodeIfPresent([EncounterType].self, forKey: .types)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        greenFlags = try c.decodeIfPresent([String].self, forKey: .greenFlags) ?? []
        redFlags = try c.decodeIfPresent([String].self, forKey: .redFlags) ?? []
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        photoDataBase64 = try c.decodeIfPresent(String.self, forKey: .photoDataBase64) ?? ""
        customEmoji = try c.decodeIfPresent(String.self, forKey: .customEmoji) ?? ""
        customEmojiBackgroundHex = try c.decodeIfPresent(String.self, forKey: .customEmojiBackgroundHex) ?? "#C084FC"
    }
}
