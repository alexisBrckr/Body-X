import Foundation
import FirebaseFirestore

@MainActor
protocol SharedStatisticsService: AnyObject {
    func loadPrivacySettings(ownerUID: String) async throws -> StatisticsPrivacySettings
    func publish(
        ownerUID: String,
        settings: StatisticsPrivacySettings,
        encounterViewModel: EncounterViewModel
    ) async throws
    func statistics(ownerUID: String) async throws -> SharedStatistics?
    func observeStatistics(
        ownerUID: String,
        onChange: @escaping @MainActor (Result<SharedStatistics?, Error>) -> Void
    ) -> any SocialObservation
    func observeCounts(
        ownerUID: String,
        onChange: @escaping @MainActor (Result<SocialCounts?, Error>) -> Void
    ) -> any SocialObservation
}

@MainActor
final class FirebaseSharedStatisticsService: SharedStatisticsService {
    private let providedDatabase: Firestore?
    private lazy var database = providedDatabase ?? Firestore.firestore()

    init(database: Firestore? = nil) {
        self.providedDatabase = database
    }

    func loadPrivacySettings(ownerUID: String) async throws -> StatisticsPrivacySettings {
        let snapshot = try await database.collection("statisticsPrivacy").document(ownerUID).getDocument()
        guard let data = snapshot.data() else {
            return StatisticsPrivacySettings()
        }

        let enabled = Set(SharedStatisticKind.allCases.filter { kind in
            data[kind.rawValue] as? Bool == true
        })
        return StatisticsPrivacySettings(enabledKinds: enabled)
    }

    func publish(
        ownerUID: String,
        settings: StatisticsPrivacySettings,
        encounterViewModel: EncounterViewModel
    ) async throws {
        let privacyReference = database.collection("statisticsPrivacy").document(ownerUID)
        let statisticsReference = database.collection("sharedStatistics").document(ownerUID)
        let batch = database.batch()

        var privacyData: [String: Any] = [
            "ownerUID": ownerUID,
            "updatedAt": FieldValue.serverTimestamp(),
            "schemaVersion": 1
        ]
        for kind in SharedStatisticKind.allCases {
            privacyData[kind.rawValue] = settings.isEnabled(kind)
        }
        batch.setData(privacyData, forDocument: privacyReference)

        if settings.hasEnabledStatistics {
            batch.setData(
                Self.makePublishedData(
                    ownerUID: ownerUID,
                    settings: settings,
                    encounterViewModel: encounterViewModel
                ),
                forDocument: statisticsReference
            )
        } else {
            batch.deleteDocument(statisticsReference)
        }

        try await batch.commit()
    }

    func statistics(ownerUID: String) async throws -> SharedStatistics? {
        let snapshot = try await database.collection("sharedStatistics").document(ownerUID).getDocument()
        guard let data = snapshot.data() else { return nil }

        return Self.decodeStatistics(data, ownerUID: ownerUID)
    }

    func observeStatistics(
        ownerUID: String,
        onChange: @escaping @MainActor (Result<SharedStatistics?, Error>) -> Void
    ) -> any SocialObservation {
        let registration = database.collection("sharedStatistics")
            .document(ownerUID)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        onChange(.failure(error))
                        return
                    }
                    guard let data = snapshot?.data() else {
                        onChange(.success(nil))
                        return
                    }
                    onChange(.success(Self.decodeStatistics(data, ownerUID: ownerUID)))
                }
            }
        return FirestoreStatisticsObservation(registration: registration)
    }

    func observeCounts(
        ownerUID: String,
        onChange: @escaping @MainActor (Result<SocialCounts?, Error>) -> Void
    ) -> any SocialObservation {
        let registration = database.collection("socialCounters")
            .document(ownerUID)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        onChange(.failure(error))
                        return
                    }
                    guard let data = snapshot?.data() else {
                        onChange(.success(nil))
                        return
                    }
                    onChange(.success(SocialCounts(
                        followerCount: max(0, Self.intValue(data["followerCount"]) ?? 0),
                        followingCount: max(0, Self.intValue(data["followingCount"]) ?? 0),
                        updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue() ?? Date()
                    )))
                }
            }
        return FirestoreStatisticsObservation(registration: registration)
    }

    private static func decodeStatistics(_ data: [String: Any], ownerUID: String) -> SharedStatistics {
        SharedStatistics(
            ownerUID: data["ownerUID"] as? String ?? ownerUID,
            updatedAt: (data["updatedAt"] as? Timestamp)?.dateValue() ?? Date(),
            bodyCount: Self.intValue(data["bodyCount"]),
            preliCount: Self.intValue(data["preliCount"]),
            kissCount: Self.intValue(data["kissCount"]),
            uniquePeopleCount: Self.intValue(data["uniquePeopleCount"]),
            currentYearCount: Self.intValue(data["currentYearCount"]),
            averageRating: data["averageRating"] as? Double,
            monthlyTrend: Self.intMap(data["monthlyTrend"]),
            activityHeatmap: Self.intMap(data["activityHeatmap"]),
            contextBreakdown: Self.intMap(data["contextBreakdown"]),
            topCity: data["topCity"] as? String
        )
    }

    private static func makePublishedData(
        ownerUID: String,
        settings: StatisticsPrivacySettings,
        encounterViewModel: EncounterViewModel
    ) -> [String: Any] {
        var data: [String: Any] = [
            "ownerUID": ownerUID,
            "updatedAt": FieldValue.serverTimestamp(),
            "schemaVersion": 1
        ]

        if settings.isEnabled(.bodyCount) {
            data[SharedStatisticKind.bodyCount.rawValue] = encounterViewModel.bodyCount
        }
        if settings.isEnabled(.preliCount) {
            data[SharedStatisticKind.preliCount.rawValue] = encounterViewModel.preliCount
        }
        if settings.isEnabled(.kissCount) {
            data[SharedStatisticKind.kissCount.rawValue] = encounterViewModel.kissCount
        }
        if settings.isEnabled(.uniquePeopleCount) {
            data[SharedStatisticKind.uniquePeopleCount.rawValue] = encounterViewModel.uniquePeopleCount
        }
        if settings.isEnabled(.currentYearCount) {
            data[SharedStatisticKind.currentYearCount.rawValue] = encounterViewModel.thisYearCount
        }
        if settings.isEnabled(.averageRating), encounterViewModel.ratedCount > 0 {
            data[SharedStatisticKind.averageRating.rawValue] = encounterViewModel.averageRating
        }
        if settings.isEnabled(.monthlyTrend) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "yyyy-MM"

            var values: [String: Int] = [:]
            for point in encounterViewModel.monthlySeries(lastMonths: 12) {
                let key = "\(formatter.string(from: point.month))|\(point.type.rawValue)"
                values[key] = point.count
            }
            data[SharedStatisticKind.monthlyTrend.rawValue] = values
        }
        if settings.isEnabled(.activityHeatmap) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "yyyy-MM-dd"

            data[SharedStatisticKind.activityHeatmap.rawValue] = Dictionary(
                uniqueKeysWithValues: encounterViewModel.dailyActivity(lastWeeks: 12)
                    .filter { !$0.isFuture }
                    .map { (formatter.string(from: $0.date), $0.count) }
            )
        }
        if settings.isEnabled(.contextBreakdown) {
            data[SharedStatisticKind.contextBreakdown.rawValue] = Dictionary(
                uniqueKeysWithValues: encounterViewModel.contextDistribution.map {
                    ($0.0.rawValue, $0.1)
                }
            )
        }
        if settings.isEnabled(.topCity), encounterViewModel.topCity != "—" {
            data[SharedStatisticKind.topCity.rawValue] = InputSanitizer.cleanSingleLine(
                encounterViewModel.topCity,
                maxLength: 80
            )
        }

        return data
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        return nil
    }

    private static func intMap(_ value: Any?) -> [String: Int]? {
        guard let raw = value as? [String: Any] else { return nil }
        return raw.reduce(into: [String: Int]()) { result, element in
            if let value = intValue(element.value) {
                result[element.key] = value
            }
        }
    }
}

@MainActor
private final class FirestoreStatisticsObservation: SocialObservation {
    private var registration: ListenerRegistration?

    init(registration: ListenerRegistration) {
        self.registration = registration
    }

    func cancel() {
        registration?.remove()
        registration = nil
    }

    deinit {
        registration?.remove()
    }
}
