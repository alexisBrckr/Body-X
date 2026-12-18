import Foundation

extension ProfileView {
    var importConfirmationMessage: String {
        guard let pendingImportBackup else { return "" }
        return L10n.text(
            "Le fichier contient \(L10n.encounterCount(pendingImportBackup.encounters.count)). Les données actuelles de cet appareil seront remplacées.",
            "The file contains \(L10n.encounterCount(pendingImportBackup.encounters.count)). Current data on this device will be replaced."
        )
    }

    func exportTransferFile() {
        guard !vm.encounters.isEmpty else {
            showBackupAlert(
                title: L10n.text("Sauvegarde impossible", "Backup unavailable"),
                message: L10n.text(
                    "Aucune rencontre à sauvegarder pour le moment.",
                    "There are no encounters to back up yet."
                )
            )
            return
        }

        do {
            let timestamp = backupFileTimestamp()
            let transferFile = makeTransferFile()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(transferFile)
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("BodyX-Backup-\(timestamp).json")
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])

            backupShareItems = [fileURL]
            showBackupShareSheet = true
        } catch {
            showBackupAlert(
                title: L10n.text("Sauvegarde impossible", "Backup unavailable"),
                message: L10n.text(
                    "Impossible de créer le fichier de transfert pour le moment.",
                    "Unable to create the transfer file right now."
                )
            )
        }
    }

    private func makeTransferFile() -> BodyXTransferFile {
        BodyXTransferFile(
            version: 2,
            createdAt: Date(),
            profile: BodyXTransferProfile(
                firstName: firstName,
                birthDateTimestamp: birthDateTimestamp,
                gender: gender,
                city: city,
                bio: bio,
                imageBase64: imageBase64,
                customEmoji: customEmoji,
                customEmojiBgHex: customEmojiBgHex,
                languageRaw: languageRaw,
                theme: theme
            ),
            persons: vm.persons,
            encounters: vm.encounters.map(normalizedEncounterForExport)
        )
    }

    private func normalizedEncounterForExport(_ encounter: Encounter) -> Encounter {
        var normalizedEncounter = encounter
        normalizedEncounter.type = encounter.primaryType
        normalizedEncounter.types = encounter.encounterTypes
        return normalizedEncounter
    }

    func handleBackupImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                showBackupAlert(
                    title: L10n.text("Import impossible", "Import unavailable"),
                    message: L10n.text(
                        "Aucun fichier n’a été sélectionné.",
                        "No file was selected."
                    )
                )
                return
            }

            do {
                let transferFile = try decodeTransferFile(from: url)
                guard !transferFile.encounters.isEmpty else {
                    showBackupAlert(
                        title: L10n.text("Import impossible", "Import unavailable"),
                        message: L10n.text(
                            "Ce fichier ne contient aucune rencontre à récupérer.",
                            "This file does not contain any encounters to restore."
                        )
                    )
                    return
                }

                pendingImportBackup = transferFile
                showImportConfirmation = true
            } catch {
                showBackupAlert(
                    title: L10n.text("Import impossible", "Import unavailable"),
                    message: backupImportErrorMessage(from: error)
                )
            }
        case .failure:
            showBackupAlert(
                title: L10n.text("Import annulé", "Import canceled"),
                message: L10n.text(
                    "Aucun fichier de sauvegarde n’a été récupéré.",
                    "No backup file was restored."
                )
            )
        }
    }

    func restorePendingBackup() {
        guard let pendingImportBackup else { return }

        do {
            try vm.replaceAll(
                with: pendingImportBackup.encounters,
                persons: pendingImportBackup.persons
            )
            applyTransferProfile(pendingImportBackup.profile)
            let restoredCount = pendingImportBackup.encounters.count
            self.pendingImportBackup = nil
            showBackupAlert(
                title: L10n.text("Import terminé", "Import complete"),
                message: L10n.text(
                    "\(L10n.encounterCount(restoredCount)) récupérée\(restoredCount > 1 ? "s" : "").",
                    "\(L10n.encounterCount(restoredCount)) restored."
                )
            )
        } catch {
            showBackupAlert(
                title: L10n.text("Import impossible", "Import unavailable"),
                message: L10n.text(
                    "Impossible d’enregistrer les données récupérées pour le moment.",
                    "Unable to save the restored data right now."
                )
            )
        }
    }

    private func applyTransferProfile(_ profile: BodyXTransferProfile?) {
        guard let profile else { return }

        firstName = InputSanitizer.cleanSingleLine(profile.firstName, maxLength: 60)
        birthDateTimestamp = min(profile.birthDateTimestamp, Date().timeIntervalSince1970)
        gender = genders.contains(profile.gender) ? profile.gender : "Non précisé"
        city = InputSanitizer.cleanSingleLine(profile.city, maxLength: 80)
        bio = InputSanitizer.cleanMultiLine(profile.bio, maxLength: 500)
        imageBase64 = profile.imageBase64
        customEmoji = InputSanitizer.cleanEmoji(profile.customEmoji)
        customEmojiBgHex = profile.customEmojiBgHex

        if AppLanguage(rawValue: profile.languageRaw) != nil {
            languageRaw = profile.languageRaw
        }

        if ["sombre", "light"].contains(profile.theme) {
            theme = profile.theme
        }
    }

    func showBackupAlert(title: String, message: String) {
        backupAlertTitle = title
        backupErrorMessage = message
        showBackupError = true
    }


}
