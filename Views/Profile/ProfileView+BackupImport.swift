import Foundation

extension ProfileView {
    func decodeTransferFile(from url: URL) throws -> BodyXTransferFile {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try readImportData(from: url)
        guard !data.isEmpty else { throw BackupImportError.emptyFile }
        if isReadableBackupNote(data: data, url: url) {
            return try parseReadableBackupNote(data: data)
        }

        let decoder = makeBackupJSONDecoder()
        if let transferFile = try? decoder.decode(BodyXTransferFile.self, from: data) {
            return transferFile
        }

        let encounters = try decoder.decode([Encounter].self, from: data)
        return BodyXTransferFile(
            version: 0,
            createdAt: Date(),
            profile: nil,
            persons: nil,
            encounters: encounters
        )
    }

    private func readImportData(from url: URL) throws -> Data {
        var importedData: Data?
        var readError: Error?
        var coordinatorError: NSError?

        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                importedData = try Data(contentsOf: coordinatedURL)
            } catch {
                readError = error
            }
        }

        if let readError {
            throw readError
        }
        if let coordinatorError {
            throw coordinatorError
        }
        guard let importedData else {
            throw BackupImportError.unreadableFile
        }

        return importedData
    }

    private func makeBackupJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()

            if let value = try? container.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: value)
            }

            let value = try container.decode(String.self)
            let isoFormatter = ISO8601DateFormatter()
            isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFormatter.date(from: value) {
                return date
            }

            isoFormatter.formatOptions = [.withInternetDateTime]
            if let date = isoFormatter.date(from: value) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported backup date format."
            )
        }
        return decoder
    }

    private func isReadableBackupNote(data: Data, url: URL) -> Bool {
        if url.pathExtension.localizedCaseInsensitiveCompare("md") == .orderedSame {
            return true
        }

        guard let text = String(data: data.prefix(256), encoding: .utf8) else {
            return false
        }

        return text.contains("# Sauvegarde Body X") || text.contains("# Body X Backup") ||
            text.contains("BODY X · Mon journal") || text.contains("BODY X · My journal")
    }

    func backupImportErrorMessage(from error: Error) -> String {
        if let backupImportError = error as? BackupImportError {
            return backupImportError.localizedMessage
        }

        return L10n.text(
            "Ce fichier ne contient pas de sauvegarde Body X lisible.",
            "This file does not contain a readable Body X backup."
        )
    }

    private func parseReadableBackupNote(data: Data) throws -> BodyXTransferFile {
        guard let text = String(data: data, encoding: .utf8) else {
            throw BackupImportError.unreadableFile
        }

        let lines = text.components(separatedBy: .newlines)
        let encounters = parseReadableEncounters(from: lines)
        guard !encounters.isEmpty else {
            throw BackupImportError.noRestorableEncounters
        }

        return BodyXTransferFile(
            version: -1,
            createdAt: Date(),
            profile: parseReadableProfile(from: lines),
            persons: nil,
            encounters: encounters
        )
    }

    private func parseReadableProfile(from lines: [String]) -> BodyXTransferProfile? {
        guard let section = readableSection(
            in: lines,
            startingWith: ["## Mon profil", "## My profile", "👤 MON PROFIL", "👤 MY PROFILE"]
        ) else {
            return nil
        }

        let importedFirstName = readableFieldValue(["Prénom", "First name"], in: section) ?? ""
        let importedAge = readableAge(from: readableFieldValue(["Âge", "Age"], in: section))
        let importedBirthDate = importedAge.flatMap { age in
            Calendar.current.date(byAdding: .year, value: -age, to: Date())
        } ?? Date(timeIntervalSince1970: birthDateTimestamp)

        return BodyXTransferProfile(
            firstName: importedFirstName,
            birthDateTimestamp: importedBirthDate.timeIntervalSince1970,
            gender: readableProfileGender(from: readableFieldValue(["Genre", "Gender"], in: section)),
            city: readableFieldValue(["Ville", "City"], in: section) ?? "",
            bio: readableQuotedBlock(["Bio"], in: section),
            imageBase64: "",
            customEmoji: "",
            customEmojiBgHex: customEmojiBgHex,
            languageRaw: languageRaw,
            theme: theme
        )
    }

    private func parseReadableEncounters(from lines: [String]) -> [Encounter] {
        var encounters: [Encounter] = []
        var currentPersonID: UUID?
        var index = 0

        while index < lines.count {
            let line = trimmedBackupLine(lines[index])

            if isReadablePersonHeading(line) {
                currentPersonID = UUID()
                index += 1
                continue
            }

            guard isReadableEncounterHeading(line) else {
                index += 1
                continue
            }

            var block: [String] = [lines[index]]
            index += 1
            while index < lines.count {
                let nextLine = trimmedBackupLine(lines[index])
                if isReadableEncounterHeading(nextLine) || isReadablePersonHeading(nextLine) || nextLine.hasPrefix("## ") || nextLine.hasPrefix("━") {
                    break
                }
                block.append(lines[index])
                index += 1
            }

            if let encounter = parseReadableEncounter(from: block, personID: currentPersonID) {
                encounters.append(encounter)
            }
        }

        return encounters
    }

    private func parseReadableEncounter(from lines: [String], personID: UUID?) -> Encounter? {
        let importedName = readableFieldValue(
            ["Prénom ou surnom", "First name or nickname"],
            in: lines
        ) ?? ""
        let firstName = InputSanitizer.cleanSingleLine(importedName, maxLength: 60)
        guard !firstName.isEmpty else { return nil }

        let summary = readableFieldValue(["Résumé", "Summary"], in: lines) ?? ""
        let types = readableEncounterTypes(from: summary)
        let location = readableLocation(from: readableFieldValue(["Lieu", "Location"], in: lines))
        let coordinates = readableCoordinates(from: readableFieldValue(["Coordonnées", "Coordinates"], in: lines))
        let pinOnMap = readableBool(from: readableFieldValue(["Afficher sur la map", "Show on map"], in: lines)) || coordinates != nil

        var encounter = Encounter(
            personId: personID,
            firstName: firstName,
            age: readableAge(from: readableFieldValue(["Âge", "Age"], in: lines)),
            date: readableDate(from: readableFieldValue(["Date"], in: lines)) ?? Date(),
            gender: nil,
            context: readableContext(from: summary),
            city: location.city,
            rating: readableRating(from: summary),
            note: readableQuotedBlock(["Mémo", "Memo"], in: lines),
            pinOnMap: pinOnMap,
            precisePlace: location.precisePlace,
            outcome: readableOutcome(from: summary),
            wouldMeetAgain: readableWouldMeetAgain(from: summary),
        )
        encounter.type = types.first
        encounter.types = types
        encounter.criteria = readableCriteria(from: readableFieldValue(["Notes", "Ratings"], in: lines))
        encounter.tags = readableList(from: readableFieldValue(["Tags"], in: lines))
        encounter.greenFlags = readableList(from: readableFieldValue(["Green flags"], in: lines))
        encounter.redFlags = readableList(from: readableFieldValue(["Red flags"], in: lines))
        encounter.latitude = coordinates?.latitude
        encounter.longitude = coordinates?.longitude
        return encounter
    }

    private func readableSection(in lines: [String], startingWith headings: [String]) -> [String]? {
        guard let startIndex = lines.firstIndex(where: { line in
            let trimmedLine = trimmedBackupLine(line)
            return headings.contains { trimmedLine.localizedCaseInsensitiveCompare($0) == .orderedSame }
        }) else {
            return nil
        }

        var section: [String] = []
        var index = startIndex + 1
        while index < lines.count {
            let line = trimmedBackupLine(lines[index])
            if line.hasPrefix("## ") || line.hasPrefix("━") {
                break
            }
            section.append(lines[index])
            index += 1
        }
        return section
    }

    private func readableFieldValue(_ labels: [String], in lines: [String]) -> String? {
        for line in lines {
            let trimmedLine = trimmedBackupLine(line)
            guard let separatorIndex = trimmedLine.firstIndex(of: ":") else { continue }

            let label = String(trimmedLine[..<separatorIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard labels.contains(where: { label.localizedCaseInsensitiveCompare($0) == .orderedSame }) else {
                continue
            }

            let valueStart = trimmedLine.index(after: separatorIndex)
            return String(trimmedLine[valueStart...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return nil
    }

    private func readableQuotedBlock(_ labels: [String], in lines: [String]) -> String {
        guard let startIndex = lines.firstIndex(where: { line in
            guard let separatorIndex = line.firstIndex(of: ":") else { return false }
            let label = String(line[..<separatorIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return labels.contains { label.localizedCaseInsensitiveCompare($0) == .orderedSame }
        }) else {
            return ""
        }

        var values: [String] = []
        var index = startIndex + 1
        while index < lines.count {
            let line = trimmedBackupLine(lines[index])
            guard line.hasPrefix(">") || line.hasPrefix("│") else {
                if line.isEmpty {
                    index += 1
                    continue
                }
                break
            }

            let text = line.dropFirst()
                .trimmingCharacters(in: .whitespaces)
            values.append(String(text))
            index += 1
        }

        return InputSanitizer.cleanMultiLine(values.joined(separator: "\n"), maxLength: 800)
    }

    private func readableLocation(from value: String?) -> (city: String, precisePlace: String) {
        let parts = (value ?? "")
            .components(separatedBy: " · ")
            .map { InputSanitizer.cleanSingleLine($0, maxLength: 160) }
            .filter { !$0.isEmpty }

        return (
            city: parts.first.map { InputSanitizer.cleanSingleLine($0, maxLength: 80) } ?? "",
            precisePlace: parts.dropFirst().joined(separator: " · ")
        )
    }

    private func readableList(from value: String?) -> [String] {
        (value ?? "")
            .split(separator: ",")
            .map { InputSanitizer.cleanSingleLine(String($0), maxLength: 40) }
            .filter { !$0.isEmpty && $0 != "—" }
    }

    private func readableAge(from value: String?) -> Int? {
        guard let value else { return nil }
        let digits = value.prefix { $0.isNumber }
        guard let age = Int(digits), age > 0 else { return nil }
        return age
    }

    private func readableBool(from value: String?) -> Bool {
        guard let value else { return false }
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.localizedCaseInsensitiveCompare("Oui") == .orderedSame ||
            cleaned.localizedCaseInsensitiveCompare("Yes") == .orderedSame ||
            cleaned.localizedCaseInsensitiveCompare("true") == .orderedSame
    }

    private func readableCoordinates(from value: String?) -> (latitude: Double, longitude: Double)? {
        guard let value else { return nil }
        let parts = value
            .replacingOccurrences(of: ";", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard parts.count == 2,
              let latitude = Double(parts[0]),
              let longitude = Double(parts[1]) else {
            return nil
        }

        return (latitude, longitude)
    }

    private func readableDate(from value: String?) -> Date? {
        guard let value else { return nil }
        let cleanValue = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))

        let formats: [(String, String)] = [
            ("fr_FR", "d MMM yyyy"),
            ("fr_FR", "d MMMM yyyy"),
            ("en_US", "MMM d, yyyy"),
            ("en_US", "MMMM d, yyyy"),
            ("en_US", "d MMM yyyy"),
            ("en_US", "d MMMM yyyy")
        ]

        for (localeIdentifier, format) in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: localeIdentifier)
            formatter.dateFormat = format
            formatter.isLenient = true
            if let date = formatter.date(from: cleanValue) {
                return date
            }
        }

        return nil
    }

    private func readableEncounterTypes(from summary: String) -> [EncounterType] {
        let matchedTypes = EncounterType.allCases.filter { type in
            summary.localizedCaseInsensitiveContains(type.localizedName)
        }
        return matchedTypes.isEmpty ? [.body] : matchedTypes
    }

    private func readableContext(from summary: String) -> EncounterContext? {
        let options: [(EncounterContext, [String])] = [
            (.app, ["App de rencontre", "Dating app"]),
            (.party, ["Soirée", "Party"]),
            (.friends, ["Amis communs", "Mutual friends"]),
            (.travel, ["Voyage", "Travel"]),
            (.work, ["Travail", "Work"]),
            (.bar, ["Bar / Club"]),
            (.other, ["Autre", "Other"])
        ]

        return options.first { _, labels in
            labels.contains { summary.localizedCaseInsensitiveContains($0) }
        }?.0
    }

    private func readableOutcome(from summary: String) -> EncounterOutcome? {
        let options: [(EncounterOutcome, [String])] = [
            (.excellent, ["Excellent"]),
            (.good, ["Bien", "Good"]),
            (.neutral, ["Moyen", "Average"]),
            (.bad, ["Pas top", "Not great"])
        ]

        return options.first { _, labels in
            labels.contains { summary.localizedCaseInsensitiveContains($0) }
        }?.0
    }

    private func readableRating(from summary: String) -> Double {
        for part in summary.components(separatedBy: " · ") {
            // « 7/10 » (format actuel) ou « 3.5/5 » (anciennes notes).
            let onTen = part.contains("/10")
            guard onTen || part.contains("/5") else { continue }
            let rawValue = part.components(separatedBy: "/").first?
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let rating = Double(rawValue) {
                return onTen ? RatingScale.stored(fromTen: rating) : RatingScale.normalized(rating)
            }
        }

        return 0
    }

    /// « ⭐️ Globale 8/10 · 😍 Beauté 7/10 » → notes par critère.
    private func readableCriteria(from value: String?) -> [String: Double]? {
        guard let value else { return nil }
        var result: [String: Double] = [:]
        for part in value.components(separatedBy: " · ") {
            guard let slash = part.range(of: "/10") else { continue }
            let beforeSlash = part[..<slash.lowerBound]
            guard let last = beforeSlash.split(separator: " ").last,
                  let number = Double(last.replacingOccurrences(of: ",", with: ".")), (0...10).contains(number) else { continue }
            if let criterion = RatingCriterion.allCases.first(where: { part.contains($0.title) }) {
                result[criterion.rawValue] = number
            }
        }
        return result.isEmpty ? nil : result
    }

    private func readableWouldMeetAgain(from summary: String) -> Bool {
        summary.localizedCaseInsensitiveContains("À revoir") ||
            summary.localizedCaseInsensitiveContains("A revoir") ||
            summary.localizedCaseInsensitiveContains("Would meet again")
    }

    private func readableProfileGender(from value: String?) -> String {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "Femme", "Woman":
            return "Femme"
        case "Homme", "Man":
            return "Homme"
        case "Non-binaire", "Non-binary":
            return "Non-binaire"
        case "Autre", "Other":
            return "Autre"
        default:
            return "Non précisé"
        }
    }

    private func isReadablePersonHeading(_ line: String) -> Bool {
        if line.hasPrefix("💫 ") {
            let title = line.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
            return title.first?.isNumber == true && title.contains(".")
        }
        guard line.hasPrefix("## ") else { return false }
        let title = line.dropFirst(3).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.first?.isNumber == true && title.contains(".")
    }

    private func isReadableEncounterHeading(_ line: String) -> Bool {
        line.hasPrefix("### Rencontre ") || line.hasPrefix("### Encounter ") ||
            line.hasPrefix("▸ Rencontre ") || line.hasPrefix("▸ Encounter ")
    }

    private func trimmedBackupLine(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

}
