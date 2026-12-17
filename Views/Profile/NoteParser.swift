import Foundation
import NaturalLanguage

/// Une rencontre devinée à partir d'un texte libre, à vérifier avant d'être ajoutée au journal.
struct NoteDraft: Identifiable, Equatable {
    enum Kind: String { case body, kiss, preli }

    var id = UUID()
    var name: String
    var date: Date?
    var city: String = ""
    var ratingTen: Double?
    var age: Int?
    var comment: String = ""
    var kind: Kind = .body
    /// Vrai si seule l'année (ou le mois) a été trouvée : la date est à préciser.
    var approximateDate = false
    var include = true
}

/// Analyse « par règles » d'une note : aucun mot-clé obligatoire, aucun format imposé.
/// Elle comprend : une liste de prénoms seuls, des dates sous toutes leurs formes courantes,
/// des titres de section (« 2023 », « Mars »), des notes (« 8/10 », « 4/5 », « ⭐️⭐️⭐️⭐️ »),
/// des villes, des âges, et rattache les lignes de détail à la rencontre qui précède.
enum NoteParser {
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> [NoteDraft] {
        var drafts: [NoteDraft] = []
        var contextYear: Int?
        var contextMonth: Int?
        var previousLineWasBlank = true

        for rawLine in text.replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") {
            let line = cleaned(rawLine)
            if line.isEmpty { previousLineWasBlank = true; continue }
            defer { previousLineWasBlank = false }

            // Titre de section : une année, un mois, ou les deux.
            if let header = header(from: line) {
                if let year = header.year { contextYear = year; if header.month == nil { contextMonth = nil } }
                if let month = header.month { contextMonth = month }
                continue
            }

            var fields = extract(line, contextYear: contextYear, contextMonth: contextMonth, now: now, calendar: calendar)

            // Ligne de détail (sans prénom en tête) : rattachée à la rencontre précédente, sauf après une ligne vide.
            let isDetailOnly = fields.name == nil
            if isDetailOnly, !previousLineWasBlank || !drafts.isEmpty, var last = drafts.popLast() {
                if last.date == nil || (last.approximateDate && !fields.approximate && fields.date != nil) { last.date = fields.date; last.approximateDate = fields.approximate }
                if last.ratingTen == nil { last.ratingTen = fields.rating }
                if last.age == nil { last.age = fields.age }
                if last.city.isEmpty { last.city = fields.city }
                if !fields.rest.isEmpty { last.comment = [last.comment, fields.rest].filter { !$0.isEmpty }.joined(separator: " · ") }
                drafts.append(last)
                continue
            }
            guard let name = fields.name else { continue }
            fields.rest = fields.rest.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:,;|·•"))
            drafts.append(NoteDraft(name: name, date: fields.date, city: capitalizedPlace(fields.city), ratingTen: fields.rating,
                                    age: fields.age, comment: fields.rest, kind: kind(of: line), approximateDate: fields.approximate))
        }
        return drafts
    }

    // MARK: - Nettoyage

    private static func cleaned(_ raw: String) -> String {
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // puces, cases, numérotation : « - », « • », « 1. », « 2) », « ☐ »
        while let first = line.first, "-–—•*·▪️◦☐☑✅✔️⬜️🔹🔸▶️➡️>".contains(first) { line.removeFirst(); line = line.trimmingCharacters(in: .whitespaces) }
        if let range = line.range(of: #"^\d{1,3}\s*[.)]\s+(?=\D)"#, options: .regularExpression) { line.removeSubrange(range) }
        return line.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Mois

    private static let months: [String: Int] = [
        "janvier": 1, "janv": 1, "jan": 1, "january": 1, "février": 2, "fevrier": 2, "févr": 2, "fev": 2, "fév": 2, "feb": 2, "february": 2,
        "mars": 3, "mar": 3, "march": 3, "avril": 4, "avr": 4, "apr": 4, "april": 4, "mai": 5, "may": 5,
        "juin": 6, "jun": 6, "june": 6, "juillet": 7, "juil": 7, "jul": 7, "july": 7, "août": 8, "aout": 8, "aug": 8, "august": 8,
        "septembre": 9, "sept": 9, "sep": 9, "september": 9, "octobre": 10, "oct": 10, "october": 10,
        "novembre": 11, "nov": 11, "november": 11, "décembre": 12, "decembre": 12, "déc": 12, "dec": 12, "december": 12
    ]
    private static let monthPattern = months.keys.sorted { $0.count > $1.count }.joined(separator: "|")

    private static func header(from line: String) -> (year: Int?, month: Int?)? {
        let stripped = line.trimmingCharacters(in: CharacterSet(charactersIn: " :#*_-–—=.").union(.whitespaces)).lowercased()
        if stripped.count > 24 { return nil }
        if let year = Int(stripped), (1990...2100).contains(year) { return (year, nil) }
        let parts = stripped.split(separator: " ").map(String.init)
        guard !parts.isEmpty, parts.count <= 2 else { return nil }
        var year: Int?, month: Int?
        for part in parts {
            if let y = Int(part), (1990...2100).contains(y) { year = y }
            else if let m = months[part.trimmingCharacters(in: CharacterSet(charactersIn: "."))] { month = m }
            else { return nil }
        }
        return (year == nil && month == nil) ? nil : (year, month)
    }

    // MARK: - Villes connues

    /// Villes et pays courants (sans accents, minuscules). L'analyse de texte d'Apple ne reconnaît pas un lieu isolé,
    /// cette liste évite de confondre « Paris » ou « marseille » avec un prénom ; le reste se corrige à la vérification.
    private static let knownPlaces: Set<String> = Set("""
    paris lyon marseille toulouse nice nantes montpellier strasbourg bordeaux lille rennes reims toulon grenoble dijon angers nimes aix aix-en-provence brest tours amiens limoges annecy perpignan metz besancon orleans rouen mulhouse caen nancy avignon cannes antibes saint-tropez la rochelle biarritz bayonne pau poitiers clermont-ferrand clermont le havre saint-etienne evry versailles boulogne nanterre creteil saint-denis montreuil vincennes ajaccio bastia corse
    bruxelles brussels liege anvers antwerp gand gent charleroi namur mons bruges louvain leuven knokke ostende
    geneve geneva lausanne zurich zurich berne bern bale basel lugano montreux luxembourg monaco
    londres london manchester liverpool edimbourg edinburgh glasgow dublin belfast birmingham bristol brighton oxford cambridge
    madrid barcelone barcelona valence valencia seville sevilla malaga ibiza majorque mallorca marbella bilbao granada
    lisbonne lisbon porto faro algarve rome roma milan milano naples napoli florence firenze venise venice turin torino bologne bologna palerme sicile sicilia sardaigne
    berlin munich francfort frankfurt hambourg hamburg cologne koln dusseldorf vienne vienna wien prague budapest varsovie warsaw cracovie krakow
    amsterdam rotterdam utrecht copenhague copenhagen stockholm oslo helsinki reykjavik athenes athens mykonos santorin crete istanbul
    malte malta valette valletta la-valette sliema paceville gozo mdina marsaxlokk birgu mellieha bugibba qawra msida gzira
    new-york newyork los-angeles las-vegas miami chicago san-francisco boston washington seattle houston dallas atlanta orlando hawai hawaii honolulu maui toronto montreal quebec vancouver ottawa mexico cancun
    rio sao-paulo buenos-aires lima bogota cuba la-havane punta-cana
    tokyo kyoto osaka seoul pekin beijing shanghai hong-kong singapour singapore bangkok phuket bali dubai doha tel-aviv jerusalem
    marrakech casablanca rabat agadir tanger tunis alger le-caire cairo dakar abidjan johannesburg le-cap cape-town nairobi zanzibar maurice reunion martinique guadeloupe
    france belgique suisse allemagne espagne italie portugal angleterre royaume-uni ecosse irlande pays-bas grece turquie maroc tunisie algerie egypte usa etats-unis canada bresil argentine japon chine thailande groenland nuuk
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))

    private static func normalizedPlace(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "fr"))
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: " ", with: "-")
    }
    private static func isKnownPlace(_ text: String) -> Bool { knownPlaces.contains(normalizedPlace(text)) }

    // MARK: - Extraction d'une ligne

    struct Fields { var approximate = false; var name: String?; var date: Date?; var rating: Double?; var age: Int?; var city = ""; var rest = "" }

    private static func extract(_ original: String, contextYear: Int?, contextMonth: Int?, now: Date, calendar: Calendar) -> Fields {
        var text = original
        var fields = Fields()

        // Note : « 8/10 », « 4,5/5 », « 15 sur 20 », « ⭐️⭐️⭐️⭐️ », « note : 8 »
        if let m = firstMatch(#"(\d{1,3}(?:[.,]\d{1,2})?)\s*(?:/|sur|out of)\s*(100|20|10|5)\b"#, in: text) {
            let value = Double(m.groups[0].replacingOccurrences(of: ",", with: ".")) ?? 0
            let scale = Double(m.groups[1]) ?? 10
            if value >= 0, value <= scale { fields.rating = (value / scale * 10 * 2).rounded() / 2 }
            text.replaceSubrange(m.range, with: " ")
        } else if let m = firstMatch(#"(⭐️|⭐|★){1,5}"#, in: text) {
            let count = text[m.range].filter { "⭐️⭐★".contains($0) }.count
            fields.rating = Double(min(count, 5)) * 2
            text.replaceSubrange(m.range, with: " ")
        } else if let m = firstMatch(#"(?i)\b(?:note|noté|notée|rating)\s*[:=]?\s*(\d{1,2}(?:[.,]\d)?)\b"#, in: text) {
            let value = Double(m.groups[0].replacingOccurrences(of: ",", with: ".")) ?? 0
            if value > 0, value <= 10 { fields.rating = value }
            text.replaceSubrange(m.range, with: " ")
        }

        // Âge : « 24 ans », « 24y »
        if let m = firstMatch(#"(?i)\b(\d{2})\s*(?:ans|an|yo|y\.o\.|years?)\b"#, in: text), let age = Int(m.groups[0]), (18...99).contains(age) {
            fields.age = age
            text.replaceSubrange(m.range, with: " ")
        }

        // Date
        let (date, remainder, approximate) = extractDate(text, contextYear: contextYear, contextMonth: contextMonth, now: now, calendar: calendar)
        fields.date = date
        fields.approximate = approximate
        text = remainder

        // Lieu explicite : « à Lyon », « @Paris », « 📍 Nice », « in London », « chez … » (non gardé)
        if let m = firstMatch(#"(?:📍|@|\b(?:à|a|au|en|in|at|dans)\s+)([A-ZÀ-ÖØ-Þ][\p{L}'’\-]+(?:\s+[A-ZÀ-ÖØ-Þ][\p{L}'’\-]+){0,2})"#, in: text) {
            fields.city = m.groups[0]
            text.replaceSubrange(m.range, with: " ")
        }

        // Séparateurs → segments
        text = text.replacingOccurrences(of: "[()\\[\\]{}]", with: " , ", options: .regularExpression)
        let segments = text.components(separatedBy: CharacterSet(charactersIn: ",;|:·•–—/")).flatMap { $0.components(separatedBy: " - ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        // Prénom : premier mot du premier segment qui ressemble à un prénom.
        var restSegments: [String] = []
        for (index, segment) in segments.enumerated() {
            if fields.name == nil, index == 0, let (name, tail) = leadingName(in: segment) {
                fields.name = name
                if !tail.isEmpty { assignPlace(from: tail, fields: &fields, rest: &restSegments) }
                continue
            }
            assignPlace(from: segment, fields: &fields, rest: &restSegments)
        }
        fields.rest = restSegments.joined(separator: " · ")
        return fields
    }

    /// Un segment est un lieu, ou commence par un lieu connu (« Londres super sympa »), ou reste un commentaire.
    private static func assignPlace(from segment: String, fields: inout Fields, rest: inout [String]) {
        guard fields.city.isEmpty else { rest.append(segment); return }
        if looksLikePlace(segment) { fields.city = segment; return }
        let words = segment.split(separator: " ").map(String.init)
        if words.count > 1 {
            for take in stride(from: min(3, words.count - 1), through: 1, by: -1) {
                let candidate = words.prefix(take).joined(separator: " ")
                if isKnownPlace(candidate) {
                    fields.city = candidate
                    rest.append(words.dropFirst(take).joined(separator: " "))
                    return
                }
            }
        }
        rest.append(segment)
    }

    private static func capitalizedPlace(_ city: String) -> String {
        guard let first = city.first, first.isLowercase else { return city }
        return city.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static let stopWords: Set<String> = ["le", "la", "les", "un", "une", "des", "du", "de", "et", "ou", "puis", "avec", "sans", "rencontre", "date", "note", "nom", "prénom", "prenom", "ville", "lieu", "age", "âge", "the", "a", "an", "and", "met", "with", "name", "city", "place", "aujourd", "hier", "ce", "cette", "mon", "ma", "mes", "il", "elle", "je", "tu", "on", "nous", "super", "bien", "bon", "très", "tres", "pas", "plus", "déjà", "deja", "encore", "aussi", "mais"]

    private static func leadingName(in segment: String) -> (String, String)? {
        let words = segment.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let first = words.first else { return nil }
        // « J'ai », « l'autre », « d'un » : début de phrase, pas un prénom. On cherche alors un prénom plus loin.
        if let apostrophe = first.firstIndex(where: { $0 == "'" || $0 == "’" }), first[first.index(after: apostrophe)...].first?.isLowercase == true || first.count <= 2 {
            return proseName(in: words)
        }
        let bare = first.trimmingCharacters(in: CharacterSet(charactersIn: ".!?\"“”'’*_"))
        guard (2...24).contains(bare.count),
              bare.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" || $0 == "." }),
              !stopWords.contains(bare.lowercased()), !isKnownPlace(bare) else {
            return words.count >= 3 ? proseName(in: words) : nil
        }
        // Minuscule en tête : accepté seulement si toute la ligne est très courte (liste de prénoms écrits sans majuscule).
        if let c = bare.first, c.isLowercase, words.count > 2 { return proseName(in: words) }
        var nameWords = [bare]
        // « Marie Claire », « Anne-Sophie » : un 2e mot capitalisé court, sauf s'il s'agit d'un lieu/mot courant.
        if words.count >= 2 {
            let second = words[1].trimmingCharacters(in: CharacterSet(charactersIn: ".!?\"“”*_"))
            if second.count >= 2, second.count <= 14, let c = second.first, c.isUppercase,
               second.allSatisfy({ $0.isLetter || $0 == "-" }), !stopWords.contains(second.lowercased()),
               !looksLikePlace(second), tagsAsPerson(bare + " " + second) { nameWords.append(second) }
        }
        let name = nameWords.joined(separator: " ")
        let tail = words.dropFirst(nameWords.count).joined(separator: " ")
        return (name.prefix(1).uppercased() + name.dropFirst(), tail)
    }

    /// Phrase libre (« J'ai rencontré Sarah hier soir ») : premier mot capitalisé qui n'est ni un mot courant ni un lieu.
    private static func proseName(in words: [String]) -> (String, String)? {
        for (index, word) in words.enumerated().dropFirst() {
            let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: ".!?\"“”,;:*_()"))
            guard (2...20).contains(bare.count), bare.first?.isUppercase == true,
                  bare.allSatisfy({ $0.isLetter || $0 == "-" }),
                  !stopWords.contains(bare.lowercased()), !isKnownPlace(bare), months[bare.lowercased()] == nil else { continue }
            var rest = words
            rest.remove(at: index)
            return (bare, rest.joined(separator: " "))
        }
        return nil
    }

    private static func tagsAsPerson(_ text: String) -> Bool {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var found = false
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if tag == .personalName, range.upperBound == text.endIndex || text[range].contains(" ") { found = true }
            return true
        }
        return found
    }

    private static func looksLikePlace(_ text: String) -> Bool {
        if isKnownPlace(text) { return true }
        guard text.count >= 3, text.count <= 40, text.first?.isUppercase == true else { return false }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var place = false
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, _ in
            if tag == .placeName || tag == .organizationName { place = true }
            return true
        }
        return place
    }

    // MARK: - Dates

    private static func extractDate(_ text: String, contextYear: Int?, contextMonth: Int?, now: Date, calendar: Calendar) -> (Date?, String, Bool) {
        var text = text
        func make(_ d: Int?, _ m: Int?, _ y: Int?) -> Date? {
            guard let m else { return nil }
            var year = y ?? contextYear ?? calendar.component(.year, from: now)
            if let y, y < 100 { year = 2000 + y }
            var comps = DateComponents(year: year, month: m, day: d ?? 1, hour: 12)
            guard let date = calendar.date(from: comps), calendar.component(.month, from: date) == m else { return nil }
            // Sans année précisée, une date future est ramenée à l'année précédente.
            if y == nil, contextYear == nil, date > now { comps.year = year - 1; return calendar.date(from: comps) }
            return date
        }
        // 12/03/2024, 12.03.24, 12-03-2024
        if let m = firstMatch(#"\b(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})\b"#, in: text),
           let d = Int(m.groups[0]), let mo = Int(m.groups[1]), let y = Int(m.groups[2]), (1...31).contains(d), (1...12).contains(mo),
           let date = make(d, mo, y) { text.replaceSubrange(m.range, with: " "); return (date, text, false) }
        // 2024-03-12
        if let m = firstMatch(#"\b(20\d{2}|19\d{2})-(\d{1,2})-(\d{1,2})\b"#, in: text),
           let y = Int(m.groups[0]), let mo = Int(m.groups[1]), let d = Int(m.groups[2]), let date = make(d, mo, y) {
            text.replaceSubrange(m.range, with: " "); return (date, text, false)
        }
        // 12 mars 2024 / 12 mars / 1er mars / March 12th
        if let m = firstMatch(#"(?i)\b(\d{1,2})(?:er|e|st|nd|rd|th)?\s+(?:de\s+|d['’])?(\#(monthPattern))\.?(?:\s+(\d{4}))?"#, in: text),
           let d = Int(m.groups[0]), let mo = months[m.groups[1].lowercased()], (1...31).contains(d),
           let date = make(d, mo, Int(m.groups[2])) { text.replaceSubrange(m.range, with: " "); return (date, text, false) }
        if let m = firstMatch(#"(?i)\b(\#(monthPattern))\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b"#, in: text),
           let mo = months[m.groups[0].lowercased()], let d = Int(m.groups[1]), (1...31).contains(d),
           let date = make(d, mo, Int(m.groups[2])) { text.replaceSubrange(m.range, with: " "); return (date, text, false) }
        // mars 2024
        if let m = firstMatch(#"(?i)\b(\#(monthPattern))\.?\s+(\d{4})\b"#, in: text),
           let mo = months[m.groups[0].lowercased()], let date = make(nil, mo, Int(m.groups[1])) {
            text.replaceSubrange(m.range, with: " "); return (date, text, true)
        }
        // 12/03 (jour/mois, année du contexte)
        if let m = firstMatch(#"\b(\d{1,2})[/.](\d{1,2})\b(?![/.]\d)"#, in: text),
           let d = Int(m.groups[0]), let mo = Int(m.groups[1]), (1...31).contains(d), (1...12).contains(mo), let date = make(d, mo, nil) {
            text.replaceSubrange(m.range, with: " "); return (date, text, false)
        }
        // Mois seul quand une ligne en contient un : « Sarah mars » est trop ambigu, on s'en tient au contexte de section.
        if let month = contextMonth, let date = make(nil, month, nil) { return (date, text, true) }
        // Une année seule en fin de ligne
        if let m = firstMatch(#"(?<![\d/])\b(19[9]\d|20\d{2})\b(?![/\d])"#, in: text), let y = Int(m.groups[0]),
           let date = calendar.date(from: DateComponents(year: y, month: 1, day: 1, hour: 12)) {
            text.replaceSubrange(m.range, with: " "); return (date, text, true)
        }
        let fallback = contextYear.flatMap { calendar.date(from: DateComponents(year: $0, month: contextMonth ?? 1, day: 1, hour: 12)) }
        return (fallback, text, fallback != nil)
    }

    // MARK: - Type

    private static func kind(of line: String) -> NoteDraft.Kind {
        let l = line.lowercased()
        if l.range(of: #"\b(bisou|bisous|kiss|smack|galoche|embrass)"#, options: .regularExpression) != nil,
           l.range(of: #"\b(sex|baise|coucher|nuit|body)"#, options: .regularExpression) == nil { return .kiss }
        if l.range(of: #"\b(preli|préli|caress|câlin|calin|massage)"#, options: .regularExpression) != nil { return .preli }
        return .body
    }

    // MARK: - Regex

    private struct Match { let range: Range<String.Index>; let groups: [String] }

    private static func firstMatch(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text) else { return nil }
        let groups = (1..<max(m.numberOfRanges, 1)).map { i -> String in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
        return Match(range: range, groups: groups)
    }
}
