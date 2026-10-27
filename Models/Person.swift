import Foundation

struct Person: Identifiable, Codable {
    var id: UUID
    var firstName: String
    var age: Int?
    var gender: Gender?
    var photoDataBase64: String
    var customEmoji: String
    var customEmojiBackgroundHex: String

    init(
        id: UUID = UUID(),
        firstName: String,
        age: Int? = nil,
        gender: Gender? = nil,
        photoDataBase64: String = "",
        customEmoji: String = "",
        customEmojiBackgroundHex: String = "#C084FC"
    ) {
        self.id = id
        self.firstName = firstName
        self.age = age
        self.gender = gender
        self.photoDataBase64 = photoDataBase64
        self.customEmoji = customEmoji
        self.customEmojiBackgroundHex = customEmojiBackgroundHex
    }

    init(encounter: Encounter, id: UUID) {
        self.init(
            id: id,
            firstName: encounter.firstName,
            age: encounter.age,
            gender: encounter.gender,
            photoDataBase64: encounter.photoDataBase64,
            customEmoji: encounter.customEmoji,
            customEmojiBackgroundHex: encounter.customEmojiBackgroundHex
        )
    }

    func applyingIdentity(to encounter: Encounter) -> Encounter {
        var updatedEncounter = encounter
        updatedEncounter.personId = id
        updatedEncounter.firstName = firstName
        updatedEncounter.age = age
        updatedEncounter.gender = gender
        updatedEncounter.photoDataBase64 = photoDataBase64
        updatedEncounter.customEmoji = customEmoji
        updatedEncounter.customEmojiBackgroundHex = customEmojiBackgroundHex
        return updatedEncounter
    }
}

struct BodyXStorageMetadata: Codable, Equatable {
    let databaseID: UUID
    let createdAt: Date
    let updatedAt: Date
    let migrationHistory: [Int]

    static func legacy(now: Date = Date()) -> BodyXStorageMetadata {
        BodyXStorageMetadata(
            databaseID: UUID(),
            createdAt: now,
            updatedAt: now,
            migrationHistory: []
        )
    }
}

struct BodyXStoredData: Codable {
    let version: Int
    let persons: [Person]
    let encounters: [Encounter]
    let metadata: BodyXStorageMetadata

    init(
        version: Int,
        persons: [Person],
        encounters: [Encounter],
        metadata: BodyXStorageMetadata = .legacy()
    ) {
        self.version = version
        self.persons = persons
        self.encounters = encounters
        self.metadata = metadata
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case persons
        case encounters
        case metadata
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        persons = try container.decode([Person].self, forKey: .persons)
        encounters = try container.decode([Encounter].self, forKey: .encounters)
        metadata = try container.decodeIfPresent(BodyXStorageMetadata.self, forKey: .metadata) ?? .legacy()
    }
}
