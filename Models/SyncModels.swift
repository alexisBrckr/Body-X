import Foundation

enum SyncRecordKind: String, Codable, CaseIterable, Sendable {
    case person
    case encounter
    case profile
}

struct SyncRecordEnvelope: Codable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let kind: SyncRecordKind
    let localID: UUID
    let revision: Int
    let modifiedAt: Date
    let deviceID: UUID
    let isDeleted: Bool
    let payload: Data?
}

struct EncryptedSyncDocument: Sendable {
    let documentID: String
    let kind: SyncRecordKind
    let revision: Int
    let modifiedAt: Date
    let isDeleted: Bool
    let ciphertext: Data?
}

struct SyncKeyEnvelope: Codable, Sendable {
    static let currentVersion = 1

    let version: Int
    let kdf: String
    let iterations: Int
    let salt: Data
    let wrappedKey: Data
    let createdAt: Date
}

struct SyncRecordState: Codable, Equatable, Sendable {
    let kind: SyncRecordKind
    let localID: UUID
    var revision: Int
    var localDigest: Data?
    var remoteModifiedAt: Date?
    var isDeleted: Bool
    var attachmentDigest: Data? = nil
}

struct SyncLocalState: Codable, Sendable {
    static let currentVersion = 1

    var version: Int
    var ownerUID: String
    var deviceID: UUID
    var records: [String: SyncRecordState]
    var lastSuccessfulSync: Date?

    init(ownerUID: String, deviceID: UUID = UUID()) {
        version = Self.currentVersion
        self.ownerUID = ownerUID
        self.deviceID = deviceID
        records = [:]
        lastSuccessfulSync = nil
    }
}

struct SyncPersonPayload: Codable, Sendable {
    let id: UUID
    let firstName: String
    let age: Int?
    let gender: Gender?
    let customEmoji: String
    let customEmojiBackgroundHex: String
    let photoMetadataVersion: Int?
    let photoDigest: Data?

    init(
        person: Person,
        photoMetadataVersion: Int? = nil,
        photoDigest: Data? = nil
    ) {
        id = person.id
        firstName = person.firstName
        age = person.age
        gender = person.gender
        customEmoji = person.customEmoji
        customEmojiBackgroundHex = person.customEmojiBackgroundHex
        self.photoMetadataVersion = photoMetadataVersion
        self.photoDigest = photoDigest
    }

    func person(photoDataBase64: String) -> Person {
        Person(
            id: id,
            firstName: firstName,
            age: age,
            gender: gender,
            photoDataBase64: photoDataBase64,
            customEmoji: customEmoji,
            customEmojiBackgroundHex: customEmojiBackgroundHex
        )
    }
}

struct SyncEncounterPayload: Codable, Sendable {
    let id: UUID
    let personID: UUID?
    let firstName: String
    let age: Int?
    let date: Date
    let gender: Gender?
    let context: EncounterContext?
    let city: String
    let rating: Double
    let note: String
    let pinOnMap: Bool
    let precisePlace: String
    let outcome: EncounterOutcome?
    let wouldMeetAgain: Bool
    let types: [EncounterType]
    let tags: [String]
    let greenFlags: [String]
    let redFlags: [String]
    let latitude: Double?
    let longitude: Double?
    let customEmoji: String
    let customEmojiBackgroundHex: String
    let photoMetadataVersion: Int?
    let photoDigest: Data?

    init(
        encounter: Encounter,
        photoMetadataVersion: Int? = nil,
        photoDigest: Data? = nil
    ) {
        id = encounter.id
        personID = encounter.personId
        firstName = encounter.firstName
        age = encounter.age
        date = encounter.date
        gender = encounter.gender
        context = encounter.context
        city = encounter.city
        rating = encounter.rating
        note = encounter.note
        pinOnMap = encounter.pinOnMap
        precisePlace = encounter.precisePlace
        outcome = encounter.outcome
        wouldMeetAgain = encounter.wouldMeetAgain
        types = encounter.encounterTypes
        tags = encounter.tags
        greenFlags = encounter.greenFlags
        redFlags = encounter.redFlags
        latitude = encounter.latitude
        longitude = encounter.longitude
        customEmoji = encounter.customEmoji
        customEmojiBackgroundHex = encounter.customEmojiBackgroundHex
        self.photoMetadataVersion = photoMetadataVersion
        self.photoDigest = photoDigest
    }

    func encounter(photoDataBase64: String) -> Encounter {
        var encounter = Encounter(
            id: id,
            personId: personID,
            firstName: firstName,
            age: age,
            date: date,
            gender: gender,
            context: context,
            city: city,
            rating: rating,
            note: note,
            pinOnMap: pinOnMap,
            precisePlace: precisePlace,
            outcome: outcome,
            wouldMeetAgain: wouldMeetAgain,
            type: types.first,
            types: types,
            tags: tags,
            greenFlags: greenFlags,
            redFlags: redFlags,
            latitude: latitude,
            longitude: longitude,
            photoDataBase64: photoDataBase64,
            customEmoji: customEmoji,
            customEmojiBackgroundHex: customEmojiBackgroundHex
        )
        encounter.type = types.first
        encounter.types = types
        return encounter
    }
}

enum SyncStatus: Equatable, Sendable {
    case disabled
    case needsRecovery
    case ready
    case syncing
    case synchronized(Date)
    case offline
    case error(String)
}
