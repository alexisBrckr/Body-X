import Foundation

extension ProfileView {
    func exportBackupNote() {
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
            let markdown = makeBackupMarkdown()
            let noteURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("BodyX-Note-\(timestamp).txt")
            try Data(markdown.utf8).write(to: noteURL, options: [.atomic, .completeFileProtection])

            backupShareItems = [noteURL]
            showBackupShareSheet = true
        } catch {
            showBackupAlert(
                title: L10n.text("Sauvegarde impossible", "Backup unavailable"),
                message: L10n.text(
                    "Impossible de créer le fichier de sauvegarde pour le moment.",
                    "Unable to create the backup file right now."
                )
            )
        }
    }

    private static let rule = "━━━━━━━━━━━━━━━━━━━━"

    /// Note lisible, pensée pour s'afficher proprement dans Notes (texte brut, sans balises) :
    /// titres en majuscules avec emoji, séparateurs, une carte par personne et par rencontre.
    /// Les lignes « Libellé : valeur » restent identiques pour pouvoir réimporter la note.
    private func makeBackupMarkdown() -> String {
        let groups = backupPersonGroups()
        var blocks: [String] = []

        blocks.append([
            L10n.text("BODY X · Mon journal", "BODY X · My journal"),
            "\(L10n.text("Sauvegarde du", "Backup of")) \(backupDateText(Date(), includesTime: true))",
            "",
            "\(L10n.personCount(groups.count)) · \(L10n.encounterCount(vm.encounters.count))"
        ].joined(separator: "\n"))

        blocks.append(makeProfileBackupSection())
        blocks.append(makePeopleSummarySection(groups))
        for (index, group) in groups.enumerated() {
            blocks.append(makePersonBackupSection(group, index: index + 1))
        }
        return blocks.joined(separator: "\n\n\(Self.rule)\n\n") + "\n"
    }

    private func makeProfileBackupSection() -> String {
        var lines: [String] = [L10n.text("👤 MON PROFIL", "👤 MY PROFILE"), ""]
        appendReadableField(L10n.text("Prénom", "First name"), firstName, to: &lines)
        appendReadableField(L10n.text("Âge", "Age"), L10n.age(computedAge), to: &lines)
        appendReadableField(L10n.text("Genre", "Gender"), gender == "Non précisé" ? "" : profileGenderLabel(gender), to: &lines)
        appendReadableField(L10n.text("Ville", "City"), city, to: &lines)
        appendReadableTextBlock("Bio", bio, to: &lines)
        return lines.joined(separator: "\n")
    }

    private func makePeopleSummarySection(_ groups: [BackupPersonGroup]) -> String {
        var lines: [String] = [L10n.text("📋 VUE D’ENSEMBLE", "📋 OVERVIEW"), ""]
        for (index, group) in groups.enumerated() {
            var parts = [L10n.encounterCount(group.encounters.count), backupPeriodText(for: group.encounters)]
            let city = primaryCityText(for: group.encounters)
            if city != "—" { parts.append(city) }
            lines.append("\(index + 1). \(group.displayName) — \(parts.joined(separator: " · "))")
        }
        return lines.joined(separator: "\n")
    }

    private func makePersonBackupSection(_ group: BackupPersonGroup, index: Int) -> String {
        var lines: [String] = []
        lines.append("💫 \(index). \(group.displayName.uppercased())")
        lines.append("\(L10n.encounterCount(group.encounters.count)) · \(backupPeriodText(for: group.encounters))")
        lines.append("")
        appendReadableField("Types", backupTypeSummary(for: group.encounters), to: &lines)
        appendReadableField(L10n.text("Contextes", "Contexts"), backupContextSummary(for: group.encounters), to: &lines)
        appendReadableField(L10n.text("Villes", "Cities"), backupFrequencySummary(group.encounters.map(\.city)), to: &lines)

        for (encounterIndex, encounter) in group.encounters.enumerated() {
            lines.append("")
            lines.append(makeEncounterBackupSection(encounter, index: encounterIndex + 1))
        }
        return lines.joined(separator: "\n")
    }

    private func makeEncounterBackupSection(_ encounter: Encounter, index: Int) -> String {
        var lines: [String] = []
        lines.append(L10n.text("▸ Rencontre \(index)", "▸ Encounter \(index)"))
        lines.append("\(L10n.text("Date", "Date")) : \(backupDateText(encounter.date))")
        appendReadableField(L10n.text("Lieu", "Location"), backupLocationText(for: encounter), to: &lines)
        appendReadableField(L10n.text("Afficher sur la map", "Show on map"), yesNo(encounter.pinOnMap), to: &lines)
        appendReadableField(L10n.text("Coordonnées", "Coordinates"), backupCoordinateText(for: encounter), to: &lines)

        let headline = backupEncounterHeadline(for: encounter)
        if !headline.isEmpty { lines.append("\(L10n.text("Résumé", "Summary")) : \(headline)") }
        let scores = backupCriteriaText(for: encounter)
        if !scores.isEmpty { lines.append("\(L10n.text("Notes", "Ratings")) : \(scores)") }

        appendReadableField(L10n.text("Prénom ou surnom", "First name or nickname"), encounter.firstName, to: &lines)
        appendReadableField(L10n.text("Âge", "Age"), encounter.age.map { L10n.age($0) } ?? "", to: &lines)
        appendReadableField("Tags", backupListText(encounter.tags), to: &lines)
        appendReadableField("Green flags", backupListText(encounter.greenFlags), to: &lines)
        appendReadableField("Red flags", backupListText(encounter.redFlags), to: &lines)
        appendReadableTextBlock(L10n.text("Mémo", "Memo"), encounter.note, to: &lines)
        return lines.joined(separator: "\n")
    }

    /// « ⭐️ Globale 8/10 · 😍 Beauté 7/10 » : les notes par critère, dans l'ordre du catalogue.
    private func backupCriteriaText(for encounter: Encounter) -> String {
        guard let scores = encounter.criteria else { return "" }
        return RatingCriterion.allCases.compactMap { criterion -> String? in
            guard let value = scores[criterion.rawValue], value > 0 else { return nil }
            return "\(criterion.emoji) \(criterion.title) \(RatingScale.number(value))/10"
        }.joined(separator: " · ")
    }

    private func backupEncounterHeadline(for encounter: Encounter) -> String {
        var parts: [String] = []

        let typeNames = encounter.encounterTypes.map(\.localizedName).joined(separator: " + ")
        if !typeNames.isEmpty {
            parts.append(typeNames)
        }
        if let context = encounter.context {
            parts.append(context.localizedName)
        }
        if encounter.rating > 0 {
            parts.append("\(RatingScale.formatted(encounter.rating))/10")
        }
        if let outcome = encounter.outcome {
            parts.append(outcome.localizedName)
        }
        if encounter.wouldMeetAgain {
            parts.append(L10n.text("À revoir", "Would meet again"))
        }

        return parts.joined(separator: " · ")
    }

    private func backupLocationText(for encounter: Encounter) -> String {
        [encounter.city, encounter.precisePlace]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func backupCoordinateText(for encounter: Encounter) -> String {
        guard let latitude = encounter.latitude, let longitude = encounter.longitude else {
            return "—"
        }

        return String(
            format: "%.6f, %.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            latitude,
            longitude
        )
    }

    private func appendReadableField(_ label: String, _ value: String, to lines: inout [String]) {
        let clean = cleanBackupValue(value)
        guard clean != "—" else { return }
        lines.append("\(label) : \(clean)")
    }

    private func appendReadableTextBlock(_ label: String, _ value: String, to lines: inout [String]) {
        let clean = cleanBackupValue(value)
        guard clean != "—" else { return }

        let quoted = clean
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { "│ \($0)" }
            .joined(separator: "\n")

        lines.append("\(label) :\n\(quoted)")
    }

    private func backupPersonGroups() -> [BackupPersonGroup] {
        Dictionary(grouping: vm.encounters) { encounter in
            encounter.personId ?? encounter.id
        }
        .map { id, encounters in
            BackupPersonGroup(
                id: id,
                displayName: backupDisplayName(for: encounters),
                encounters: encounters.sorted { $0.date > $1.date }
            )
        }
        .sorted { lhs, rhs in
            let lhsDate = lhs.encounters.first?.date ?? .distantPast
            let rhsDate = rhs.encounters.first?.date ?? .distantPast
            return lhsDate > rhsDate
        }
    }

    private func backupDisplayName(for encounters: [Encounter]) -> String {
        encounters
            .map { $0.firstName.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .max { $0.count < $1.count } ?? L10n.text("Personne inconnue", "Unknown person")
    }

    private func primaryCityText(for encounters: [Encounter]) -> String {
        backupFrequencySummary(encounters.map(\.city))
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "—"
    }

    private func backupPeriodText(for encounters: [Encounter]) -> String {
        guard let first = encounters.map(\.date).min(), let last = encounters.map(\.date).max() else {
            return "—"
        }

        if Calendar.current.isDate(first, inSameDayAs: last) {
            return backupDateText(first)
        }

        return "\(backupDateText(first)) - \(backupDateText(last))"
    }

    private func backupTypeSummary(for encounters: [Encounter]) -> String {
        let parts = EncounterType.allCases.compactMap { type -> String? in
            let count = encounters.filter { $0.hasType(type) }.count
            return count > 0 ? "\(type.localizedName) (\(count))" : nil
        }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }

    private func backupContextSummary(for encounters: [Encounter]) -> String {
        let parts = EncounterContext.allCases.compactMap { context -> String? in
            let count = encounters.filter { $0.context == context }.count
            return count > 0 ? "\(context.localizedName) (\(count))" : nil
        }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }

    private func backupFrequencySummary(_ values: [String]) -> String {
        let cleaned = values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let parts = Dictionary(grouping: cleaned) { $0 }
            .map { ($0.key, $0.value.count) }
            .sorted {
                if $0.1 == $1.1 {
                    return $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending
                }
                return $0.1 > $1.1
            }
            .map { "\($0.0) (\($0.1))" }

        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }

    private func backupListText(_ values: [String]) -> String {
        let cleaned = values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return cleaned.isEmpty ? "—" : cleaned.joined(separator: ", ")
    }

    private func cleanBackupValue(_ value: String) -> String {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "—" : clean
    }

    private func backupDateText(_ date: Date, includesTime: Bool = false) -> String {
        L10n.date(date, includesTime: includesTime)
    }

    func backupFileTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter.string(from: Date())
    }

    private func yesNo(_ value: Bool) -> String {
        L10n.yesNo(value)
    }
}
