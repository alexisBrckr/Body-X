import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Analyse avancée d'une note par le modèle d'Apple Intelligence, exécuté sur l'appareil :
/// le texte ne quitte jamais l'iPhone. Disponible seulement sur les appareils compatibles.
enum NoteAIExtractor {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.availability == .available }
        #endif
        return false
    }

    /// Renvoie nil si le modèle n'est pas disponible ou échoue : l'appelant bascule sur l'analyse par règles.
    static func extract(from text: String, now: Date = Date()) async -> [NoteDraft]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isAvailable {
            return await run(text, now: now)
        }
        #endif
        return nil
    }

    /// Découpe le texte en morceaux courts (le modèle a une mémoire limitée), en coupant entre deux lignes.
    static func chunks(of text: String, maxLength: Int = 1_100) -> [String] {
        var result: [String] = []
        var current = ""
        for line in text.components(separatedBy: "\n") {
            if current.count + line.count + 1 > maxLength, !current.isEmpty { result.append(current); current = "" }
            current += (current.isEmpty ? "" : "\n") + String(line.prefix(maxLength))
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.append(current) }
        return result
    }

    /// « 2024-03-12 », « 2024-03 », « 2024 » → date et indicateur d'approximation.
    static func parseDate(_ text: String, calendar: Calendar = .current) -> (Date, Bool)? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "-").compactMap { Int($0) }
        guard let year = parts.first, (1990...2100).contains(year) else { return nil }
        let month = parts.count > 1 ? parts[1] : 1
        let day = parts.count > 2 ? parts[2] : 1
        guard (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              calendar.component(.month, from: date) == month else { return nil }
        return (date, parts.count < 3)
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func run(_ text: String, now: Date) async -> [NoteDraft]? {
        var drafts: [NoteDraft] = []
        let year = Calendar.current.component(.year, from: now)
        for chunk in chunks(of: text) {
            do {
                let session = LanguageModelSession(instructions: """
                Tu lis une note personnelle, souvent désordonnée, où une personne garde la trace de ses rencontres. \
                Extrais UNE entrée par personne rencontrée, dans l'ordre du texte. Ne rien inventer : laisse vide ce qui n'est pas écrit. \
                Une ligne contenant seulement un prénom est une rencontre. Un titre comme « 2023 » ou « Mars » donne la date des lignes suivantes. \
                Nous sommes en \(year).
                """)
                let response = try await session.respond(to: "Note :\n\(chunk)", generating: AIEncounterList.self)
                for item in response.content.encounters {
                    let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, name.count <= 40 else { continue }
                    let parsed = parseDate(item.date)
                    drafts.append(NoteDraft(
                        name: name,
                        date: parsed?.0,
                        city: item.place.trimmingCharacters(in: .whitespacesAndNewlines),
                        ratingTen: item.ratingOutOfTen >= 0 && item.ratingOutOfTen <= 10 ? item.ratingOutOfTen : nil,
                        comment: item.comment.trimmingCharacters(in: .whitespacesAndNewlines),
                        approximateDate: parsed?.1 ?? false))
                }
            } catch {
                return nil   // contexte saturé, contenu refusé, modèle indisponible : on laisse l'analyse par règles
            }
        }
        return drafts
    }
    #endif
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AIEncounterList {
    @Guide(description: "Une entrée par personne rencontrée, dans l'ordre du texte")
    var encounters: [AIEncounter]
}

@available(iOS 26.0, *)
@Generable
struct AIEncounter {
    @Guide(description: "Prénom ou surnom, tel qu'il est écrit")
    var name: String
    @Guide(description: "Date au format AAAA-MM-JJ si elle est connue, sinon AAAA-MM ou AAAA, sinon vide")
    var date: String
    @Guide(description: "Ville, lieu ou pays, vide si absent")
    var place: String
    @Guide(description: "Note ramenée sur 10 si une note est écrite, sinon -1")
    var ratingOutOfTen: Double
    @Guide(description: "Remarques de l'auteur sur la personne ou la soirée, résumées en une phrase, vide si aucune")
    var comment: String
}
#endif
