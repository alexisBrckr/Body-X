import SwiftUI

/// Import depuis une note : l'utilisateur colle son texte, l'app propose des rencontres, il vérifie puis valide.
/// Rien n'est ajouté au journal avant la validation, et le texte n'est ni enregistré ni envoyé.
struct NoteImportView: View {
    @EnvironmentObject private var vm: EncounterViewModel
    @Environment(\.dismiss) private var dismiss
    /// Appelé si le texte collé est une note exportée par Body X (restauration exacte plutôt qu'analyse).
    var onBodyXNote: ((String) -> Void)? = nil

    @State private var text = ""
    @State private var drafts: [NoteDraft] = []
    @State private var stage: Stage = .input
    @State private var isAnalyzing = false
    @State private var usedAI = false
    @State private var useAI = true
    @State private var importedCount = 0

    private enum Stage { case input, review, done }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .input: inputStage
                case .review: reviewStage
                case .done: doneStage
                }
            }
            .navigationTitle(L10n.text("Importer une note", "Import a note"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Fermer", "Close")) { dismiss() }
                }
            }
        }
    }

    // MARK: Étape 1 : coller

    private var inputStage: some View {
        List {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 220)
                    .autocorrectionDisabled()
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(L10n.text("Colle ici le texte de ta note", "Paste your note here"))
                                .foregroundColor(.secondary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                Button {
                    if let pasted = UIPasteboard.general.string { text = String(pasted.prefix(60_000)) }
                } label: {
                    Label(L10n.text("Coller", "Paste"), systemImage: "doc.on.clipboard")
                }
            } footer: {
                Text(L10n.text("Le texte reste sur cet appareil.", "The text stays on this device."))
            }

            if NoteAIExtractor.isAvailable {
                Section {
                    Toggle(L10n.text("Analyse avancée (IA sur l'appareil)", "Advanced analysis (on-device AI)"), isOn: $useAI)
                        .tint(.themeAccent)
                }
            }

            Section {
                Button {
                    Task { await analyze() }
                } label: {
                    HStack {
                        Spacer()
                        if isAnalyzing { ProgressView() } else { Text(L10n.text("Analyser", "Analyze")).font(.headline) }
                        Spacer()
                    }
                }
                .disabled(isAnalyzing || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: Étape 2 : vérifier

    private var reviewStage: some View {
        List {
            Section {
                if drafts.isEmpty {
                    Text(L10n.text("Aucune rencontre détectée.", "No encounter detected."))
                        .foregroundColor(.secondary)
                }
                ForEach($drafts) { $draft in
                    DraftRow(draft: $draft, isDuplicate: isDuplicate(draft))
                }
                .onDelete { drafts.remove(atOffsets: $0) }
            } header: {
                Text(L10n.text("\(drafts.filter(\.include).count) sur \(drafts.count) à importer",
                               "\(drafts.filter(\.include).count) of \(drafts.count) to import"))
            } footer: {
                Text(usedAI
                     ? L10n.text("Analysé par l'IA de l'appareil. Vérifie les noms, dates et lieux.", "Analyzed by the on-device AI. Check names, dates and places.")
                     : L10n.text("Vérifie les noms, dates et lieux avant d'importer.", "Check names, dates and places before importing."))
            }

            Section {
                Button {
                    importDrafts()
                } label: {
                    HStack {
                        Spacer()
                        Text(L10n.text("Importer", "Import")).font(.headline)
                        Spacer()
                    }
                }
                .disabled(drafts.filter(\.include).isEmpty)
                Button(L10n.text("Retour au texte", "Back to text")) { stage = .input }
            }
        }
    }

    private var doneStage: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundColor(.themeAccent)
            Text(L10n.text("\(importedCount) rencontre\(importedCount > 1 ? "s" : "") ajoutée\(importedCount > 1 ? "s" : "")",
                           "\(importedCount) encounter\(importedCount == 1 ? "" : "s") added"))
                .font(.title3.weight(.semibold))
            Button(L10n.text("Terminé", "Done")) { dismiss() }.buttonStyle(.borderedProminent).tint(.themeAccent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Actions

    private func analyze() async {
        isAnalyzing = true
        defer { isAnalyzing = false }
        let source = String(text.prefix(60_000))
        if let onBodyXNote, text.contains("BODY X · Mon journal") || text.contains("BODY X · My journal") {
            onBodyXNote(text)
            return
        }
        var result: [NoteDraft]?
        if useAI, NoteAIExtractor.isAvailable { result = await NoteAIExtractor.extract(from: source) }
        usedAI = result != nil && !(result?.isEmpty ?? true)
        if !usedAI { result = NoteParser.parse(source) }
        drafts = Array((result ?? []).prefix(500))
        stage = .review
    }

    private func isDuplicate(_ draft: NoteDraft) -> Bool {
        let name = draft.name.lowercased()
        let calendar = Calendar.current
        return vm.encounters.contains { existing in
            existing.firstName.lowercased() == name &&
            (draft.date == nil || calendar.isDate(existing.date, inSameDayAs: draft.date!))
        }
    }

    private func importDrafts() {
        let chosen = drafts.filter { $0.include && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        let encounters = chosen.map { draft -> Encounter in
            var encounter = Encounter(
                firstName: InputSanitizer.cleanSingleLine(draft.name, maxLength: 40),
                age: draft.age,
                date: draft.date ?? Date(),
                gender: nil,
                context: nil,
                city: InputSanitizer.cleanSingleLine(draft.city, maxLength: 80),
                rating: draft.ratingTen.map { RatingScale.stored(fromTen: $0) } ?? 0,
                note: InputSanitizer.cleanMultiLine(draft.comment, maxLength: 800),
                pinOnMap: false)
            if let ten = draft.ratingTen { encounter.criteria = [RatingCriterion.overall.rawValue: ten] }
            switch draft.kind {
            case .body: encounter.type = .body; encounter.types = [.body]
            case .kiss: encounter.type = .kiss; encounter.types = [.kiss]
            case .preli: encounter.type = .preli; encounter.types = [.preli]
            }
            return encounter
        }
        vm.addBatch(encounters)
        importedCount = encounters.count
        text = ""
        stage = .done
    }
}

private struct DraftRow: View {
    @Binding var draft: NoteDraft
    let isDuplicate: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: $draft.include).labelsHidden().tint(.themeAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.name).font(.system(size: 16, weight: .semibold))
                    Text(summary).font(.caption).foregroundColor(.secondary).lineLimit(2)
                }
                Spacer()
                Button { withAnimation { expanded.toggle() } } label: {
                    Image(systemName: expanded ? "chevron.up" : "pencil").font(.footnote.weight(.semibold))
                }
                .buttonStyle(.plain).foregroundColor(.themeAccent)
            }
            if isDuplicate {
                Label(L10n.text("Déjà dans ton journal ?", "Already in your journal?"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundColor(.orange)
            }
            if expanded {
                TextField(L10n.text("Prénom", "Name"), text: $draft.name)
                HStack {
                    Toggle(L10n.text("Date", "Date"), isOn: Binding(
                        get: { draft.date != nil },
                        set: { draft.date = $0 ? (draft.date ?? Date()) : nil; draft.approximateDate = false }
                    ))
                    if draft.date != nil {
                        DatePicker("", selection: Binding(get: { draft.date ?? Date() }, set: { draft.date = $0; draft.approximateDate = false }),
                                   displayedComponents: .date).labelsHidden()
                    }
                }
                TextField(L10n.text("Ville", "City"), text: $draft.city)
                CriterionSliderRow(criterion: .overall, value: Binding(
                    get: { draft.ratingTen ?? 0 }, set: { draft.ratingTen = $0 > 0 ? $0 : nil }))
                TextField(L10n.text("Commentaire", "Comment"), text: $draft.comment, axis: .vertical)
            }
        }
        .padding(.vertical, 4)
        .opacity(draft.include ? 1 : 0.45)
    }

    private var summary: String {
        var parts: [String] = []
        if let date = draft.date {
            let text = draft.approximateDate
                ? date.formatted(.dateTime.year())
                : date.formatted(date: .abbreviated, time: .omitted)
            parts.append(draft.approximateDate ? L10n.text("\(text) (à préciser)", "\(text) (to refine)") : text)
        } else {
            parts.append(L10n.text("sans date : aujourd'hui", "no date: today"))
        }
        if !draft.city.isEmpty { parts.append(draft.city) }
        if let rating = draft.ratingTen { parts.append("\(RatingScale.number(rating))/10") }
        if !draft.comment.isEmpty { parts.append(draft.comment) }
        return parts.joined(separator: " · ")
    }
}
