import Foundation
import Combine

class EncounterViewModel: ObservableObject {
    enum SortOption: CaseIterable {
        case none
        case alphabetical
        case kiss
        case preli
        case body
        case rating
        
        var label: String {
            switch self {
            case .none: return L10n.text("Par défaut", "Default")
            case .alphabetical: return L10n.text("Ordre alphabétique", "Alphabetical")
            case .kiss: return "Kiss"
            case .preli: return "Preli"
            case .body: return "Body"
            case .rating: return L10n.text("Meilleure note", "Best rated")
            }
        }
    }

    @Published var encounters: [Encounter] = []
    @Published private(set) var persons: [Person] = []
    @Published var searchQuery: String = ""
    @Published var selectedYear: String = "Tous"
    @Published var sortOption: SortOption = .none
    @Published private(set) var loadingState: DataLoadingState = .loading
    @Published private(set) var storageErrorMessage: String?
    private var storageMetadata: BodyXStorageMetadata?
    private let migrationManager: DataMigrationManager
    private let rateLimiter = RateLimiter()

    init(migrationManager: DataMigrationManager? = nil) {
        let manager = migrationManager ?? DataMigrationManager(secureStorage: SecureStorage())
        self.migrationManager = manager
        load()
    }
    
    struct PersonSummary: Identifiable {
        let id: UUID
        let displayName: String
        let firstDate: Date
        let lastDate: Date
        let encounterCount: Int
        
        var relationDurationText: String {
            let months = max(1, Calendar.current.dateComponents([.month], from: firstDate, to: lastDate).month ?? 0)
            if months < 12 { return L10n.text("\(months) mois", "\(months) month\(months > 1 ? "s" : "")") }
            let years = months / 12
            let remainingMonths = months % 12
            if remainingMonths == 0 {
                return L10n.text("\(years) an\(years > 1 ? "s" : "")", "\(years) year\(years > 1 ? "s" : "")")
            }
            return L10n.text(
                "\(years) an\(years > 1 ? "s" : "") \(remainingMonths) mois",
                "\(years) year\(years > 1 ? "s" : "") \(remainingMonths) month\(remainingMonths > 1 ? "s" : "")"
            )
        }
        
        var isLongTerm: Bool {
            (Calendar.current.dateComponents([.month], from: firstDate, to: lastDate).month ?? 0) >= 2
        }
    }
    
    struct AlphabeticalPersonGroup: Identifiable {
        let id: UUID
        let displayName: String
        let encounters: [Encounter]
    }

    var availableYears: [String] {
        ["Tous"] + Set(encounters.map { $0.yearString }).sorted(by: >)
    }

    var filteredEncounters: [Encounter] {
        let filtered = encounters.filter { e in
            (searchQuery.isEmpty || e.firstName.localizedCaseInsensitiveContains(searchQuery)) &&
            (selectedYear == "Tous" || e.yearString == selectedYear)
        }
        return sort(filtered, by: sortOption)
    }

    var groupedByYear: [(String, [Encounter])] {
        let g = Dictionary(grouping: filteredEncounters) { $0.yearString }
        return g.keys.sorted(by: >).map { ($0, g[$0]!) }
    }
    
    var personSummaries: [PersonSummary] {
        let grouped = Dictionary(grouping: encounters) { $0.personId }
        return grouped.compactMap { personId, list in
            guard let personId else { return nil }
            let sorted = list.sorted { $0.date < $1.date }
            guard let first = sorted.first, let last = sorted.last else { return nil }
            return PersonSummary(
                id: personId,
                displayName: displayName(for: sorted),
                firstDate: first.date,
                lastDate: last.date,
                encounterCount: sorted.count
            )
        }
        .sorted { $0.lastDate > $1.lastDate }
    }
    
    var alphabeticalPersonGroups: [AlphabeticalPersonGroup] {
        let filtered = encounters.filter { e in
            (searchQuery.isEmpty || e.firstName.localizedCaseInsensitiveContains(searchQuery)) &&
            (selectedYear == "Tous" || e.yearString == selectedYear)
        }
        let grouped = Dictionary(grouping: filtered) { $0.personId }
        return grouped.compactMap { personId, list in
            guard let personId else { return nil }
            let sorted = list.sorted { $0.date > $1.date }
            guard !sorted.isEmpty else { return nil }
            return AlphabeticalPersonGroup(
                id: personId,
                displayName: displayName(for: sorted),
                encounters: sorted
            )
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
    
    private func sort(_ list: [Encounter], by option: SortOption) -> [Encounter] {
        switch option {
        case .none:
            return list.sorted { $0.date > $1.date }
        case .alphabetical:
            return list.sorted { $0.firstName.localizedCaseInsensitiveCompare($1.firstName) == .orderedAscending }
        case .kiss:
            return list
                .filter { $0.hasType(.kiss) }
                .sorted { $0.date > $1.date }
        case .preli:
            return list
                .filter { $0.hasType(.preli) }
                .sorted { $0.date > $1.date }
        case .body:
            return list
                .filter { $0.hasType(.body) }
                .sorted { $0.date > $1.date }
        case .rating:
            // Meilleure note d'abord ; à note égale, la plus récente ; les rencontres non notées à la fin.
            return list.sorted {
                if $0.rating != $1.rating { return $0.rating > $1.rating }
                return $0.date > $1.date
            }
        }
    }

    var mappableEncounters: [Encounter] { encounters.filter { $0.pinOnMap && $0.coordinate != nil } }
    var totalCount: Int { encounters.count }
    var uniquePeopleCount: Int { uniquePersonCount(in: encounters) }
    var bodyCount: Int { count(for: .body) }
    var kissCount: Int { count(for: .kiss) }
    var preliCount: Int { count(for: .preli) }
    var thisYearCount: Int {
        let y = Calendar.current.component(.year, from: Date())
        return encounters.filter { Calendar.current.component(.year, from: $0.date) == y }.count
    }
    var averageRating: Double {
        averageRating(in: encounters)
    }
    var averageRatingString: String { averageRating > 0 ? RatingScale.formattedAverage(averageRating) : "—" }
    var ratedCount: Int { normalizedRatings(in: encounters).count }
    var topCity: String {
        CityNormalizer.top(encounters.map(\.city), limit: 1).first?.city ?? "—"
    }
    var ratingDistribution: [Double: Int] {
        var d = Dictionary(uniqueKeysWithValues: RatingScale.values.map { ($0, 0) })
        encounters.filter { $0.rating > 0 }.forEach { d[RatingScale.normalized($0.rating), default: 0] += 1 }
        return d
    }
    var contextDistribution: [(EncounterContext, Int)] {
        Dictionary(grouping: encounters.compactMap(\.context)) { $0 }
            .map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }
    
    struct MonthlyPoint: Identifiable {
        var id: String { "\(month.timeIntervalSince1970)-\(type.rawValue)" }
        let month: Date
        let type: EncounterType
        let count: Int
    }

    struct DailyActivityPoint: Identifiable {
        var id: Date { date }
        let date: Date
        let count: Int
        let isFuture: Bool
    }
    
    struct ComparisonSummary {
        let current: Int
        let previous: Int
        var delta: Int { current - previous }
        var deltaPercent: Double {
            guard previous > 0 else { return current > 0 ? 100 : 0 }
            return (Double(delta) / Double(previous)) * 100
        }
    }
    
    func count(for type: EncounterType) -> Int {
        uniquePersonCount(in: encounters.filter { $0.hasType(type) })
    }
    
    func thisYearCount(for type: EncounterType) -> Int {
        let y = Calendar.current.component(.year, from: Date())
        let encountersThisYear = encounters.filter {
            $0.hasType(type) &&
            Calendar.current.component(.year, from: $0.date) == y
        }
        return uniquePersonCount(in: encountersThisYear)
    }

    private func uniquePersonCount(in encounters: [Encounter]) -> Int {
        Set(encounters.map { $0.personId ?? $0.id }).count
    }
    
    func averageRatingString(for type: EncounterType) -> String {
        let average = averageRating(for: type)
        return average > 0 ? RatingScale.formattedAverage(average) : "—"
    }

    func averageRating(for type: EncounterType) -> Double {
        averageRating(in: encounters.filter { $0.hasType(type) })
    }

    func ratedCount(for type: EncounterType) -> Int {
        normalizedRatings(in: encounters.filter { $0.hasType(type) }).count
    }
    
    func topCity(for type: EncounterType) -> String {
        CityNormalizer.top(encounters.filter { $0.hasType(type) }.map(\.city), limit: 1).first?.city ?? "—"
    }
    
    func ratingDistribution(for type: EncounterType) -> [Double: Int] {
        var d = Dictionary(uniqueKeysWithValues: RatingScale.values.map { ($0, 0) })
        encounters
            .filter { $0.hasType(type) && $0.rating > 0 }
            .forEach { d[RatingScale.normalized($0.rating), default: 0] += 1 }
        return d
    }
    
    func contextDistribution(for type: EncounterType) -> [(EncounterContext, Int)] {
        Dictionary(grouping: encounters.filter { $0.hasType(type) }.compactMap(\.context)) { $0 }
            .map { ($0.key, $0.value.count) }
            .sorted { $0.1 > $1.1 }
    }

    private func averageRating(in encounters: [Encounter]) -> Double {
        let ratings = normalizedRatings(in: encounters)
        guard !ratings.isEmpty else { return 0 }
        return ratings.reduce(0, +) / Double(ratings.count)
    }

    private func normalizedRatings(in encounters: [Encounter]) -> [Double] {
        encounters
            .map { RatingScale.normalized($0.rating) }
            .filter { $0 > 0 }
    }
    
    func monthlySeries(lastMonths: Int? = nil, type selectedType: EncounterType? = nil) -> [MonthlyPoint] {
        let calendar = Calendar.current
        let now = Date()
        let types = selectedType.map { [$0] } ?? EncounterType.allCases
        let relevantEncounters = encounters.filter { encounter in
            guard let selectedType else { return true }
            return encounter.hasType(selectedType)
        }

        let currentMonth = monthStart(for: now, calendar: calendar)
        let firstMonth = relevantEncounters
            .map { monthStart(for: $0.date, calendar: calendar) }
            .min() ?? currentMonth

        let startMonth: Date
        if let lastMonths {
            startMonth = calendar.date(byAdding: .month, value: -(max(1, lastMonths) - 1), to: currentMonth) ?? currentMonth
        } else {
            startMonth = firstMonth
        }

        let monthCount = max(0, calendar.dateComponents([.month], from: startMonth, to: currentMonth).month ?? 0)
        let months: [Date] = (0...monthCount).compactMap { offset in
            calendar.date(byAdding: .month, value: offset, to: startMonth)
        }

        var result: [MonthlyPoint] = []
        for monthDate in months {
            let comp = calendar.dateComponents([.year, .month], from: monthDate)
            for type in types {
                let encountersForMonth = encounters.filter { encounter in
                    let eComp = calendar.dateComponents([.year, .month], from: encounter.date)
                    return eComp.year == comp.year &&
                        eComp.month == comp.month &&
                        encounter.hasType(type)
                }
                let count = uniquePersonCount(in: encountersForMonth)
                result.append(MonthlyPoint(month: monthDate, type: type, count: count))
            }
        }
        return result
    }

    private func monthStart(for date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    func dailyActivity(lastWeeks: Int = 12, type selectedType: EncounterType? = nil) -> [DailyActivityPoint] {
        let calendar = Calendar.current
        let totalDays = max(1, lastWeeks * 7)
        let today = calendar.startOfDay(for: Date())
        let currentWeekStart = startOfWeek(containing: today, calendar: calendar)
        guard let startDate = calendar.date(byAdding: .weekOfYear, value: -(lastWeeks - 1), to: currentWeekStart) else {
            return []
        }

        let relevantEncounters = encounters.filter { encounter in
            let day = calendar.startOfDay(for: encounter.date)
            guard day >= startDate && day <= today else { return false }
            guard let selectedType else { return true }
            return encounter.hasType(selectedType)
        }
        let counts = Dictionary(grouping: relevantEncounters) { encounter in
            calendar.startOfDay(for: encounter.date)
        }
        .mapValues(\.count)

        return (0..<totalDays).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startDate) else {
                return nil
            }
            return DailyActivityPoint(date: date, count: counts[date] ?? 0, isFuture: date > today)
        }
    }

    private func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }
    
    func monthlyComparison(for type: EncounterType, referenceDate: Date = Date()) -> ComparisonSummary {
        let calendar = Calendar.current
        let currentComp = calendar.dateComponents([.year, .month], from: referenceDate)
        let previousDate = calendar.date(byAdding: .month, value: -1, to: referenceDate) ?? referenceDate
        let previousComp = calendar.dateComponents([.year, .month], from: previousDate)
        
        let currentEncounters = encounters.filter { e in
            let c = calendar.dateComponents([.year, .month], from: e.date)
            return c.year == currentComp.year &&
                c.month == currentComp.month &&
                e.hasType(type)
        }
        let previousEncounters = encounters.filter { e in
            let c = calendar.dateComponents([.year, .month], from: e.date)
            return c.year == previousComp.year &&
                c.month == previousComp.month &&
                e.hasType(type)
        }

        let current = uniquePersonCount(in: currentEncounters)
        let previous = uniquePersonCount(in: previousEncounters)
        
        return ComparisonSummary(current: current, previous: previous)
    }

    func add(_ e: Encounter) {
        guard rateLimiter.allows("encounter.add", interval: 0.6) else { return }
        performMutation {
            var encounter = e
            let personID = encounter.personId ?? UUID()
            encounter.personId = personID

            if let person = person(withID: personID) {
                encounter = person.applyingIdentity(to: encounter)
            } else {
                persons.append(Person(encounter: encounter, id: personID))
            }

            encounters.insert(encounter, at: 0)
        }
    }

    /// Ajoute plusieurs rencontres d'un coup (import d'une note) : une seule sauvegarde, une personne par prénom.
    func addBatch(_ list: [Encounter]) {
        guard !list.isEmpty else { return }
        performMutation {
            var personByName: [String: UUID] = [:]
            for e in list {
                var encounter = e
                let key = e.firstName.lowercased()
                let personID = encounter.personId ?? personByName[key] ?? UUID()
                personByName[key] = personID
                encounter.personId = personID
                if let person = person(withID: personID) {
                    encounter = person.applyingIdentity(to: encounter)
                } else {
                    persons.append(Person(encounter: encounter, id: personID))
                }
                encounters.insert(encounter, at: 0)
            }
        }
    }

    func update(_ e: Encounter) {
        guard rateLimiter.allows("encounter.update", interval: 0.4) else { return }
        performMutation {
            guard let encounterIndex = encounters.firstIndex(where: { $0.id == e.id }) else { return }

            var encounter = e
            let personID = encounter.personId ?? encounters[encounterIndex].personId ?? UUID()
            encounter.personId = personID
            upsertPersonIdentity(from: encounter, personID: personID)
            encounters[encounterIndex] = encounter
            synchronizeEncounterIdentities(for: personID)
        }
    }

    func delete(_ e: Encounter) {
        guard rateLimiter.allows("encounter.delete", interval: 0.25) else { return }
        performMutation {
            encounters.removeAll { $0.id == e.id }
            _ = removeOrphanedPersons()
        }
    }

    func delete(at offsets: IndexSet, in list: [Encounter]) {
        guard rateLimiter.allows("encounter.deleteBatch", interval: 0.25) else { return }
        performMutation {
            let ids = offsets.map { list[$0].id }
            encounters.removeAll { ids.contains($0.id) }
            _ = removeOrphanedPersons()
        }
    }
    
    func clearAll() {
        guard rateLimiter.allows("encounter.clearAll", interval: 1.5) else { return }
        performMutation {
            searchQuery = ""
            selectedYear = "Tous"
            sortOption = .none
            encounters = []
            persons = []
        }
    }

    /// Vide le journal local pour passer à un autre compte. Renvoie `true` seulement si le journal
    /// est réellement vide et enregistré ; sinon rien n'est considéré comme effacé.
    func eraseJournalForAccountSwitch() -> Bool {
        guard !loadingState.preventsWrites else { return false }
        searchQuery = ""
        selectedYear = "Tous"
        sortOption = .none
        let previousEncounters = encounters
        let previousPersons = persons
        let previousMetadata = storageMetadata
        encounters = []
        persons = []
        do {
            try persist()
            return true
        } catch {
            encounters = previousEncounters
            persons = previousPersons
            storageMetadata = previousMetadata
            setStorageFailure(error)
            return false
        }
    }

    func replaceAll(with importedEncounters: [Encounter], persons importedPersons: [Person]? = nil) throws {
        guard !loadingState.preventsWrites else { throw DataMigrationError.decoding }
        _ = try migrationManager.createManualRecoveryBackup()
        let previousEncounters = encounters
        let previousPersons = persons
        let previousMetadata = storageMetadata

        encounters = normalizedImportedEncounters(importedEncounters)
        persons = importedPersons ?? []
        _ = createMissingPersonsFromEncounters()
        _ = removeOrphanedPersons()
        synchronizeAllEncounterIdentities()
        do {
            try persist()
            searchQuery = ""
            selectedYear = "Tous"
            sortOption = .none
        } catch {
            encounters = previousEncounters
            persons = previousPersons
            storageMetadata = previousMetadata
            setStorageFailure(error)
            throw error
        }
    }

    // MARK: - Synchronisation

    /// Photo du journal pour la synchro ; `nil` tant que le journal n'est pas pleinement chargé
    /// (on ne synchronise jamais un journal en erreur, pour ne rien effacer par accident).
    func syncSnapshot() -> JournalSnapshot? {
        guard loadingState != .loading, !loadingState.preventsWrites else { return nil }
        return JournalSnapshot(persons: persons, encounters: encounters)
    }

    /// Applique les changements reçus d'un autre appareil, puis enregistre.
    func applySyncChanges(_ changes: JournalChanges) {
        guard !changes.isEmpty else { return }
        performMutation {
            for person in changes.persons {
                if let index = persons.firstIndex(where: { $0.id == person.id }) { persons[index] = person }
                else { persons.append(person) }
            }
            for encounter in changes.encounters {
                if let index = encounters.firstIndex(where: { $0.id == encounter.id }) { encounters[index] = encounter }
                else { encounters.append(encounter) }
            }
            encounters.removeAll { changes.deletedEncounterIDs.contains($0.id) }
            persons.removeAll { changes.deletedPersonIDs.contains($0.id) }
        }
    }

    func encounters(forPersonID personID: UUID) -> [Encounter] {
        encounters
            .filter { $0.personId == personID }
            .sorted { $0.date > $1.date }
    }
    
    func personSummary(for personID: UUID) -> PersonSummary? {
        personSummaries.first { $0.id == personID }
    }
    
    func latestEncounter(for personID: UUID) -> Encounter? {
        encounters(forPersonID: personID).first
    }

    func person(for personID: UUID) -> Person? {
        person(withID: personID)
    }

    func person(for encounter: Encounter) -> Person? {
        guard let personID = encounter.personId else { return nil }
        return person(withID: personID)
    }

    @discardableResult
    func createManualRecoveryBackup() throws -> URL? {
        try migrationManager.createManualRecoveryBackup()
    }

    func retryLoading() {
        load()
    }

    func restoreAutomaticRecoveryBackup() {
        do {
            let result = try migrationManager.restoreAutomaticBackup()
            apply(result)
        } catch {
            setStorageFailure(error)
        }
    }

    private func load() {
        loadingState = .loading
        storageErrorMessage = nil
        do {
            let result = try migrationManager.load()
            apply(result)
        } catch DataMigrationError.missingEncryptionKey {
            loadingState = .missingEncryptionKey
            storageErrorMessage = L10n.text(
                "Le fichier chiffré est présent, mais sa clé locale est absente sur cet appareil. Aucun fichier n’a été modifié.",
                "The encrypted file is present, but its local key is missing on this device. No file was modified."
            )
        } catch DataMigrationError.decryption {
            loadingState = .decryptionError
            storageErrorMessage = L10n.text(
                "Les données chiffrées existent, mais elles ne peuvent pas être déverrouillées. Aucun fichier n’a été modifié.",
                "Encrypted data exists but cannot be unlocked. No file was modified."
            )
        } catch DataMigrationError.decoding {
            loadingState = .decodingError
            storageErrorMessage = L10n.text(
                "Le fichier a été déchiffré mais son contenu est illisible. Aucun fichier n’a été remplacé.",
                "The file was decrypted but its contents are unreadable. No file was replaced."
            )
        } catch DataMigrationError.futureVersion(let version) {
            loadingState = .incompatibleFutureVersion(version)
            storageErrorMessage = L10n.text(
                "Ces données proviennent d’une version plus récente de Body X.",
                "This data comes from a newer version of Body X."
            )
        } catch {
            setStorageFailure(error)
        }
    }

    private func apply(_ result: DataLoadResult) {
        persons = result.data.persons
        encounters = result.data.encounters
        storageMetadata = result.data.metadata
        loadingState = result.state
        storageErrorMessage = nil
    }

    private func persist() throws {
        let stored = try migrationManager.save(
            persons: persons,
            encounters: encounters,
            previousMetadata: storageMetadata
        )
        storageMetadata = stored.metadata
        loadingState = .loaded
        storageErrorMessage = nil
    }

    private func performMutation(_ mutation: () -> Void) {
        guard !loadingState.preventsWrites else { return }
        let previousEncounters = encounters
        let previousPersons = persons
        let previousMetadata = storageMetadata
        mutation()
        do {
            try persist()
        } catch {
            encounters = previousEncounters
            persons = previousPersons
            storageMetadata = previousMetadata
            setStorageFailure(error)
        }
    }

    private func setStorageFailure(_ error: Error) {
        loadingState = .recoveryRequired
        storageErrorMessage = L10n.text(
            "L’enregistrement sécurisé a échoué. Les données précédentes ont été conservées.",
            "Secure saving failed. The previous data was preserved."
        )
    }

    private func normalizedImportedEncounters(_ importedEncounters: [Encounter]) -> [Encounter] {
        var normalizedEncounters = importedEncounters
        var nameToPersonID: [String: UUID] = [:]

        for index in normalizedEncounters.indices {
            let encounterTypes = normalizedEncounters[index].encounterTypes
            normalizedEncounters[index].type = encounterTypes.first
            normalizedEncounters[index].types = encounterTypes

            let key = normalizedName(normalizedEncounters[index].firstName)
            if let personId = normalizedEncounters[index].personId {
                if !key.isEmpty && nameToPersonID[key] == nil {
                    nameToPersonID[key] = personId
                }
                continue
            }

            if let existingID = nameToPersonID[key], !key.isEmpty {
                normalizedEncounters[index].personId = existingID
            } else {
                let newID = UUID()
                normalizedEncounters[index].personId = newID
                if !key.isEmpty {
                    nameToPersonID[key] = newID
                }
            }
        }

        return normalizedEncounters.sorted { $0.date > $1.date }
    }

    @discardableResult
    private func removeLegacySampleEncountersIfNeeded() -> Bool {
        let originalCount = encounters.count
        encounters.removeAll { isLegacySampleEncounter($0) }
        return encounters.count != originalCount
    }

    private func isLegacySampleEncounter(_ encounter: Encounter) -> Bool {
        let signature = [
            encounter.firstName,
            encounter.city,
            encounter.note,
            encounter.primaryType.rawValue,
            RatingScale.formatted(encounter.rating)
        ].joined(separator: "|")

        let legacySampleSignatures: Set<String> = [
            "Léa B.|Paris 11e|Super soirée chez des amis. On a vraiment bien accroché.|Bodycount|5",
            "Jules M.|Lyon|Rencontre via une app, très sympa.|Kisscount|4",
            "Sophie R.|Bordeaux||Prelicount|3",
            "Tom K.|Paris 9e|Soirée inoubliable.|Bodycount|5",
            "Camille A.|Ibiza|Vacances parfaites.|Kisscount|4"
        ]

        return legacySampleSignatures.contains(signature)
    }
    
    @discardableResult
    private func assignMissingPersonIDs() -> Bool {
        var didUpdate = false
        var nameToPersonID: [String: UUID] = [:]
        
        for index in encounters.indices {
            if let personId = encounters[index].personId {
                let key = normalizedName(encounters[index].firstName)
                if !key.isEmpty && nameToPersonID[key] == nil {
                    nameToPersonID[key] = personId
                }
                continue
            }
            
            let key = normalizedName(encounters[index].firstName)
            let resolvedID: UUID
            if let existingID = nameToPersonID[key], !key.isEmpty {
                resolvedID = existingID
            } else {
                resolvedID = UUID()
                if !key.isEmpty {
                    nameToPersonID[key] = resolvedID
                }
            }
            encounters[index].personId = resolvedID
            didUpdate = true
        }
        return didUpdate
    }

    @discardableResult
    private func createMissingPersonsFromEncounters() -> Bool {
        var didUpdate = false
        let encountersByPerson = Dictionary(grouping: encounters) { $0.personId }

        for (personID, personEncounters) in encountersByPerson {
            guard let personID, person(withID: personID) == nil else { continue }
            guard let latestEncounter = personEncounters.max(by: { $0.date < $1.date }) else { continue }
            persons.append(Person(encounter: latestEncounter, id: personID))
            didUpdate = true
        }

        return didUpdate
    }

    @discardableResult
    private func removeOrphanedPersons() -> Bool {
        let usedPersonIDs = Set(encounters.compactMap(\.personId))
        let originalCount = persons.count
        persons.removeAll { !usedPersonIDs.contains($0.id) }
        return persons.count != originalCount
    }

    private func person(withID personID: UUID) -> Person? {
        persons.first { $0.id == personID }
    }

    private func upsertPersonIdentity(from encounter: Encounter, personID: UUID) {
        let person = Person(encounter: encounter, id: personID)
        if let index = persons.firstIndex(where: { $0.id == personID }) {
            persons[index] = person
        } else {
            persons.append(person)
        }
    }

    private func synchronizeAllEncounterIdentities() {
        let personsByID = Dictionary(uniqueKeysWithValues: persons.map { ($0.id, $0) })
        for index in encounters.indices {
            guard let personID = encounters[index].personId,
                  let person = personsByID[personID] else { continue }
            encounters[index] = person.applyingIdentity(to: encounters[index])
        }
    }

    private func synchronizeEncounterIdentities(for personID: UUID) {
        guard let person = person(withID: personID) else { return }
        for index in encounters.indices where encounters[index].personId == personID {
            encounters[index] = person.applyingIdentity(to: encounters[index])
        }
    }
    
    private func normalizedName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .diacriticInsensitive, locale: .current)
            .lowercased()
    }
    
    private func displayName(for encounters: [Encounter]) -> String {
        encounters
            .map(\.firstName)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .max(by: { $0.count < $1.count }) ?? "Inconnu"
    }
}


/// Nettoie les villes saisies : retire les pays, codes postaux et arrondissements
/// (« Paris 12 », « Lyon 3e » deviennent « Paris », « Lyon ») pour que les statistiques regroupent les vraies villes.
enum CityNormalizer {
    private static let countryNames: Set<String> = {
        var names = Set<String>()
        for code in Locale.Region.isoRegions.map(\.identifier) {
            for id in ["fr", "en"] {
                if let name = Locale(identifier: id).localizedString(forRegionCode: code) {
                    names.insert(fold(name))
                }
            }
        }
        return names.union(["usa", "uk", "royaume uni", "etats unis"])
    }()

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// La ville nettoyée, ou nil si la valeur n'est pas une ville (vide, pays...).
    static func normalize(_ raw: String) -> String? {
        var city = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else { return nil }
        city = city.replacingOccurrences(of: #"\b\d{5}\b"#, with: "", options: .regularExpression)
        city = city.replacingOccurrences(of: #"(?i)\s*\b\d{1,2}\s*(er|re|e|eme|ème|th|st|nd|rd)?\s*(arrondissement|arr\.?)?\s*$"#, with: "", options: .regularExpression)
        city = city.replacingOccurrences(of: #"(?i)\s*\barrondissement\b.*$"#, with: "", options: .regularExpression)
        city = city.trimmingCharacters(in: CharacterSet(charactersIn: " ,-–"))
        guard !city.isEmpty, !countryNames.contains(fold(city)) else { return nil }
        return city
    }

    /// Villes les plus fréquentes, regroupées sans tenir compte de la casse ni des accents.
    static func top(_ rawCities: [String], limit: Int) -> [(city: String, count: Int)] {
        var counts: [String: (name: String, count: Int)] = [:]
        for raw in rawCities {
            guard let city = normalize(raw) else { continue }
            let key = fold(city)
            counts[key, default: (city, 0)].count += 1
        }
        return counts.values
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
            .prefix(limit).map { ($0.name, $0.count) }
    }
}
