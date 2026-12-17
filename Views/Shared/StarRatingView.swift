import SwiftUI

/// La note est stockée de 0 à 5 (format historique, compatible avec la synchro et les anciens journaux)
/// et affichée sur 10 : une étoile et demie = 3 / 10. Pas de 0,5 point sur 10.
enum RatingScale {
    static let minimum: Double = 0.25
    static let maximum: Double = 5
    static let step: Double = 0.25
    static let displayFactor: Double = 2
    static let values: [Double] = stride(from: minimum, through: maximum, by: step).map { $0 }
    static let descendingValues: [Double] = Array(values.reversed())

    static func normalized(_ rating: Double) -> Double {
        let rounded = (rating / step).rounded() * step
        return min(max(rounded, 0), maximum)
    }

    /// Note affichée sur 10 (ex. « 7 » ou « 7,5 »), sans l'unité.
    static func formatted(_ rating: Double) -> String {
        number(normalized(rating) * displayFactor)
    }

    static func formattedAverage(_ rating: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        let shown = rating * displayFactor
        return formatter.string(from: NSNumber(value: shown)) ?? String(format: "%.1f", shown)
    }

    /// Valeur sur 10 → note stockée.
    static func stored(fromTen value: Double) -> Double { normalized(value / displayFactor) }

    static func number(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 { return String(Int(value)) }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Critères de notation

/// Critères proposés à la saisie d'une rencontre. Chaque note est sur 10 ;
/// la note globale de la rencontre est la note « Globale » si elle est renseignée, sinon la moyenne des critères.
enum RatingCriterion: String, CaseIterable, Identifiable {
    case overall, beauty, feeling, kiss, chemistry, tenderness, performance, humor, conversation, hygiene, place

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .overall: return "⭐️"
        case .beauty: return "😍"
        case .feeling: return "💫"
        case .kiss: return "😘"
        case .chemistry: return "⚡️"
        case .tenderness: return "🤍"
        case .performance: return "🔥"
        case .humor: return "😄"
        case .conversation: return "💬"
        case .hygiene: return "🧼"
        case .place: return "📍"
        }
    }

    var title: String {
        switch self {
        case .overall: return L10n.text("Globale", "Overall")
        case .beauty: return L10n.text("Beauté", "Looks")
        case .feeling: return L10n.text("Feeling", "Feeling")
        case .kiss: return L10n.text("Qualité du bisou", "Kiss quality")
        case .chemistry: return L10n.text("Alchimie", "Chemistry")
        case .tenderness: return L10n.text("Tendresse", "Tenderness")
        case .performance: return L10n.text("Performance", "Performance")
        case .humor: return L10n.text("Humour", "Humor")
        case .conversation: return L10n.text("Conversation", "Conversation")
        case .hygiene: return L10n.text("Hygiène", "Hygiene")
        case .place: return L10n.text("Ambiance du lieu", "Atmosphere")
        }
    }

    static let defaultEnabled: Set<RatingCriterion> = [.overall, .beauty, .feeling]
    static let storageKey = "settings.ratingCriteria"
    /// Réglage : la note globale est calculée automatiquement (moyenne des autres notes) et le tri « Meilleure note » apparaît.
    static let autoOverallKey = "settings.ratingAutoOverall"

    /// Critères activés dans le Profil, dans l'ordre du catalogue. « Globale » est toujours disponible si rien n'est choisi.
    static func enabled(_ raw: String) -> [RatingCriterion] {
        let set: Set<RatingCriterion> = raw.isEmpty
            ? defaultEnabled
            : Set(raw.split(separator: ",").compactMap { RatingCriterion(rawValue: String($0)) })
        let list = allCases.filter { set.contains($0) }
        return list.isEmpty ? [.overall] : list
    }

    static func serialize(_ criteria: Set<RatingCriterion>) -> String {
        allCases.filter { criteria.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    /// Moyenne (sur 10) des critères notés, sans la note globale. nil s'il n'y en a aucun.
    static func average(of values: [String: Double]) -> Double? {
        let valid = values.filter { $0.key != RatingCriterion.overall.rawValue && $0.value > 0 }
        guard !valid.isEmpty else { return nil }
        return valid.values.reduce(0, +) / Double(valid.count)
    }

    /// Note stockée (0...5) calculée d'après des notes sur 10.
    static func storedRating(from values: [String: Double]) -> Double {
        let valid = values.filter { $0.value > 0 }
        if let overall = valid[RatingCriterion.overall.rawValue] { return RatingScale.stored(fromTen: overall) }
        guard !valid.isEmpty else { return 0 }
        return RatingScale.stored(fromTen: valid.values.reduce(0, +) / Double(valid.count))
    }
}

struct StarRatingView: View {
    let rating: Double
    var size: CGFloat = 14
    var color: Color = .yellow

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                let state = starState(for: i)
                Image(systemName: state.systemImage)
                    .font(.system(size: size))
                    .foregroundColor(state.isSelected ? color : Color(.systemGray4))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Note", "Rating"))
        .accessibilityValue("\(RatingScale.formatted(rating)) / 10")
    }

    private func starState(for position: Int) -> StarState {
        let fullValue = Double(position)
        if rating >= fullValue {
            return .full
        }
        if rating >= fullValue - 0.5 {
            return .half
        }
        return .empty
    }
}

struct StarPickerView: View {
    @Binding var rating: Double
    var size: CGFloat = 28

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...5, id: \.self) { i in
                ZStack {
                    let state = starState(for: i)
                    Image(systemName: state.systemImage)
                        .font(.system(size: size))
                        .foregroundColor(state.isSelected ? .yellow : Color(.systemGray4))

                    HStack(spacing: 0) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                rating = Double(i) - 0.5
                            }
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                rating = Double(i)
                            }
                    }
                }
                .frame(width: size, height: size)
                .accessibilityLabel(L10n.text("\(RatingScale.formatted(Double(i))) étoiles", "\(RatingScale.formatted(Double(i))) stars"))
                .animation(.easeInOut(duration: 0.15), value: rating)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Note", "Rating"))
        .accessibilityValue("\(RatingScale.formatted(rating)) / 10")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                rating = min(RatingScale.maximum, rating + RatingScale.step)
            case .decrement:
                rating = max(RatingScale.minimum, rating - RatingScale.step)
            @unknown default:
                break
            }
        }
    }

    private func starState(for position: Int) -> StarState {
        let fullValue = Double(position)
        if rating >= fullValue {
            return .full
        }
        if rating >= fullValue - 0.5 {
            return .half
        }
        return .empty
    }
}

private enum StarState {
    case empty
    case half
    case full

    var systemImage: String {
        switch self {
        case .empty: return "star"
        case .half: return "star.leadinghalf.filled"
        case .full: return "star.fill"
        }
    }

    var isSelected: Bool {
        switch self {
        case .empty: return false
        case .half, .full: return true
        }
    }
}


/// Une ligne de saisie : emoji, nom du critère, note sur 10 et curseur (0 = non noté).
struct CriterionSliderRow: View {
    let criterion: RatingCriterion
    @Binding var value: Double

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(criterion.emoji)
                Text(criterion.title).font(.system(size: 15, weight: .medium))
                Spacer()
                Text(value > 0 ? "\(RatingScale.number(value)) / 10" : "—")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundColor(value > 0 ? .themeAccent : .secondary)
            }
            Slider(value: $value, in: 0...10, step: 0.5)
                .tint(.themeAccent)
                .accessibilityLabel(criterion.title)
        }
        .padding(.vertical, 4)
    }
}
