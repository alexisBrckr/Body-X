import Foundation
import Observation

@MainActor
@Observable
final class SharedStatisticsViewModel {
    private let service: any SharedStatisticsService
    private let encounterViewModel: EncounterViewModel
    private var currentUID: String?
    private var automaticPublishTask: Task<Void, Never>?
    private var statisticsObservation: (any SocialObservation)?
    private var countsObservation: (any SocialObservation)?

    private(set) var settings = StatisticsPrivacySettings()
    private(set) var isLoading = false
    private(set) var isPublishing = false
    private(set) var lastPublishedAt: Date?
    private(set) var errorMessage: String?
    private(set) var noticeMessage: String?
    private(set) var viewedStatistics: SharedStatistics?
    private(set) var observedOwnerUID: String?
    private(set) var statisticsAccessError = false
    private(set) var viewedCounts: SocialCounts?

    init(
        encounterViewModel: EncounterViewModel,
        service: (any SharedStatisticsService)? = nil
    ) {
        self.encounterViewModel = encounterViewModel
        self.service = service ?? FirebaseSharedStatisticsService()
    }

    func accountChanged(to uid: String?) async {
        stopObservingStatistics()
        automaticPublishTask?.cancel()
        currentUID = uid
        settings = StatisticsPrivacySettings()
        lastPublishedAt = nil
        errorMessage = nil
        noticeMessage = nil

        guard let uid else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            settings = try await service.loadPrivacySettings(ownerUID: uid)
        } catch {
            errorMessage = L10n.text(
                "Impossible de charger les préférences de confidentialité.",
                "Unable to load privacy preferences."
            )
        }
    }

    func set(_ kind: SharedStatisticKind, enabled: Bool) async {
        var updated = settings
        updated.set(kind, enabled: enabled)
        await publish(settings: updated)
    }

    func publishNow() async {
        await publish(settings: settings)
    }

    func localDataChanged() {
        guard settings.hasEnabledStatistics, currentUID != nil else { return }
        automaticPublishTask?.cancel()
        automaticPublishTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await self?.publishNow()
            } catch {
                return
            }
        }
    }

    func sharedStatistics(ownerUID: String) async throws -> SharedStatistics? {
        try await service.statistics(ownerUID: ownerUID)
    }

    func startObservingStatistics(ownerUID: String) {
        guard observedOwnerUID != ownerUID || statisticsObservation == nil else { return }
        stopObservingStatistics()
        observedOwnerUID = ownerUID
        statisticsAccessError = false
        statisticsObservation = service.observeStatistics(ownerUID: ownerUID) { [weak self] result in
            guard let self, self.observedOwnerUID == ownerUID else { return }
            switch result {
            case .success(let statistics):
                self.viewedStatistics = statistics
                self.statisticsAccessError = false
            case .failure:
                self.viewedStatistics = nil
                self.statisticsAccessError = true
            }
        }
        countsObservation = service.observeCounts(ownerUID: ownerUID) { [weak self] result in
            guard let self, self.observedOwnerUID == ownerUID else { return }
            if case .success(let counts) = result {
                self.viewedCounts = counts
            } else {
                self.viewedCounts = nil
            }
        }
    }

    func stopObservingStatistics() {
        statisticsObservation?.cancel()
        statisticsObservation = nil
        countsObservation?.cancel()
        countsObservation = nil
        observedOwnerUID = nil
        viewedStatistics = nil
        viewedCounts = nil
        statisticsAccessError = false
    }

    func clearMessages() {
        errorMessage = nil
        noticeMessage = nil
    }

    private func publish(settings updatedSettings: StatisticsPrivacySettings) async {
        guard let uid = currentUID, !isPublishing else { return }
        isPublishing = true
        errorMessage = nil
        noticeMessage = nil
        defer { isPublishing = false }

        do {
            try await service.publish(
                ownerUID: uid,
                settings: updatedSettings,
                encounterViewModel: encounterViewModel
            )
            settings = updatedSettings
            lastPublishedAt = Date()
            noticeMessage = updatedSettings.hasEnabledStatistics
                ? L10n.text("Statistiques autorisées mises à jour.", "Allowed statistics updated.")
                : L10n.text("Toutes les statistiques partagées ont été retirées.", "All shared statistics were removed.")
        } catch {
            errorMessage = L10n.text(
                "Les réglages n’ont pas été publiés. Tes anciennes autorisations restent inchangées.",
                "The settings were not published. Your previous permissions remain unchanged."
            )
        }
    }
}
