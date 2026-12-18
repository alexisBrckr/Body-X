import SwiftUI

// MARK: - KPI Card
struct KPICard: View {
    let icon: String
    let color: Color
    let value: String
    let label: String
    var detail: String? = nil
    /// Emoji de l'app (🔥 😘 ✨) : remplace le symbole quand il est fourni.
    var emoji: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let emoji {
                Text(emoji)
                    .font(.system(size: 20))
                    .frame(height: 22, alignment: .leading)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(color)
                    .frame(height: 22, alignment: .leading)
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            if let detail {
                Text(detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.themeSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.themeSilver.opacity(0.25), lineWidth: 1)
        )
        .cornerRadius(16)
    }
}

struct MonthlyEvolutionChartView: View {
    let points: [EncounterViewModel.MonthlyPoint]
    let visibleTypes: [EncounterType]
    @State private var selectedMonth: Date?

    private var months: [Date] {
        Array(Set(points.map(\.month))).sorted()
    }

    private var maxMonthlyTotal: Int {
        max(1, months.map(totalCount(for:)).max() ?? 0)
    }

    private var displayedMonth: Date? {
        selectedMonth ?? months.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let displayedMonth {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(monthTitle(displayedMonth))
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text(L10n.text(
                            "\(totalCount(for: displayedMonth)) rencontre\(totalCount(for: displayedMonth) > 1 ? "s" : "")",
                            "\(totalCount(for: displayedMonth)) encounter\(totalCount(for: displayedMonth) == 1 ? "" : "s")"
                        ))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    }

                    HStack(spacing: 8) {
                        ForEach(visibleTypes, id: \.self) { type in
                            MonthlyTypeChip(
                                title: "\(type.emoji) \(shortTitle(for: type))",
                                count: count(for: type, in: displayedMonth),
                                color: statsColor(for: type)
                            )
                        }
                    }
                }
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 14) {
                        ForEach(months, id: \.self) { month in
                            let total = totalCount(for: month)
                            let isSelected = displayedMonth == month

                            VStack(spacing: 6) {
                                Text(total > 0 ? "\(total)" : "")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.secondary)
                                    .frame(height: 12)

                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color(.systemGray6))
                                        .frame(width: 34, height: 118)

                                    VStack(spacing: 1) {
                                        ForEach(visibleTypes, id: \.self) { type in
                                            let count = count(for: type, in: month)
                                            if count > 0 {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(statsColor(for: type))
                                                    .frame(width: 34, height: barHeight(for: count))
                                            }
                                        }
                                    }
                                }

                                Text(monthLabel(month))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(isSelected ? .primary : .secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(width: 48)
                            }
                            .frame(width: 54)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(isSelected ? Color.themeAccent.opacity(0.10) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(isSelected ? Color.themeAccent.opacity(0.55) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedMonth = month
                            }
                            .id(month)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                }
                .frame(height: 164)
                .onAppear {
                    scrollToLatestMonth(with: proxy)
                }
                .onChange(of: months.last) {
                    scrollToLatestMonth(with: proxy)
                }
            }

            HStack(spacing: 10) {
                ForEach(visibleTypes, id: \.self) { type in
                    Text("\(type.emoji) \(shortTitle(for: type))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(statsColor(for: type))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(statsColor(for: type).opacity(0.14))
                        .clipShape(Capsule())
                }
            }
        }
    }

    private func scrollToLatestMonth(with proxy: ScrollViewProxy) {
        guard let lastMonth = months.last else { return }
        if selectedMonth == nil {
            selectedMonth = lastMonth
        }
        DispatchQueue.main.async {
            proxy.scrollTo(lastMonth, anchor: .trailing)
        }
    }

    private func count(for type: EncounterType, in month: Date) -> Int {
        points.first { $0.month == month && $0.type == type }?.count ?? 0
    }

    private func totalCount(for month: Date) -> Int {
        visibleTypes.reduce(0) { total, type in
            total + count(for: type, in: month)
        }
    }

    private func barHeight(for count: Int) -> CGFloat {
        max(5, 118 * CGFloat(count) / CGFloat(maxMonthlyTotal))
    }

    private func monthLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        return formatter.string(from: date)
    }

    private func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: date)
    }
}

struct MonthlyTypeChip: View {
    let title: String
    let count: Int
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
            Text("\(count)")
                .font(.system(size: 11, weight: .bold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.14))
        .clipShape(Capsule())
    }
}

struct ActivityHeatmapView: View {
    let points: [EncounterViewModel.DailyActivityPoint]
    var encounters: [Encounter] = []
    @State private var selectedDay: Date?

    private var selectedDayEncounters: [Encounter] {
        guard let selectedDay else { return [] }
        let calendar = Calendar.current
        return encounters.filter { calendar.isDate($0.date, inSameDayAs: selectedDay) }
    }

    @ViewBuilder
    private var selectedDayDetail: some View {
        if let selectedDay {
            let items = selectedDayEncounters
            let formatter: DateFormatter = {
                let f = DateFormatter()
                f.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
                f.dateStyle = .full
                return f
            }()
            VStack(alignment: .leading, spacing: 6) {
                Text(formatter.string(from: selectedDay).capitalized)
                    .font(.system(size: 13, weight: .semibold))
                if items.isEmpty {
                    Text(L10n.text("Aucune rencontre ce jour-là", "No encounter that day"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                } else {
                    let average = items.map(\.rating).reduce(0, +) / Double(items.count)
                    let typeText = EncounterType.allCases.compactMap { type -> String? in
                        let n = items.filter { $0.hasType(type) }.count
                        return n > 0 ? "\(shortTitle(for: type)) \(n)" : nil
                    }.joined(separator: " · ")
                    Text(L10n.text(
                        "\(items.count) rencontre\(items.count > 1 ? "s" : "") · note moyenne \(RatingScale.formattedAverage(average))",
                        "\(items.count) encounter\(items.count == 1 ? "" : "s") · average rating \(RatingScale.formattedAverage(average))"
                    ))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    if !typeText.isEmpty {
                        Text(typeText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.themeAccent)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var weeks: [[EncounterViewModel.DailyActivityPoint]] {
        stride(from: 0, to: points.count, by: 7).map { start in
            Array(points[start..<min(start + 7, points.count)])
        }
    }

    private var maxCount: Int {
        max(1, points.filter { !$0.isFuture }.map(\.count).max() ?? 0)
    }

    private var totalCount: Int {
        points.filter { !$0.isFuture }.map(\.count).reduce(0, +)
    }

    private var activeDays: Int {
        points.filter { !$0.isFuture && $0.count > 0 }.count
    }

    private var dayLabels: [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        let symbols = formatter.veryShortWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        let startIndex = min(max(0, Calendar.current.firstWeekday - 1), symbols.count - 1)
        let reordered = Array(symbols[startIndex...]) + Array(symbols[..<startIndex])
        return reordered.map { String($0.prefix(1)).uppercased() }
    }

    private var summaryText: String {
        if totalCount == 0 {
            return L10n.text("Aucune activité récente", "No recent activity")
        }

        return L10n.text(
            "\(totalCount) rencontre\(totalCount > 1 ? "s" : "") · \(activeDays) jour\(activeDays > 1 ? "s" : "") actif\(activeDays > 1 ? "s" : "")",
            "\(totalCount) encounter\(totalCount == 1 ? "" : "s") · \(activeDays) active day\(activeDays == 1 ? "" : "s")"
        )
    }

    private var dateRangeText: String {
        let completedDays = points.filter { !$0.isFuture }
        guard let first = completedDays.first?.date, let last = completedDays.last?.date else {
            return ""
        }

        return "\(shortDate(first)) - \(shortDate(last))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(summaryText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Text(dateRangeText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }

            HStack(alignment: .top, spacing: 7) {
                VStack(spacing: 4) {
                    Text("")
                        .frame(width: 14, height: 12)

                    ForEach(Array(dayLabels.enumerated()), id: \.offset) { _, label in
                        Text(label)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 14, height: 14)
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 4) {
                            ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                                VStack(spacing: 4) {
                                    Text(weekNumberText(for: week))
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundColor(.secondary)
                                        .frame(width: 14, height: 12)

                                    ForEach(week) { day in
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(color(for: day))
                                            .frame(width: 14, height: 14)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3)
                                                    .stroke(Color.themeSilver.opacity(day.count > 0 ? 0 : 0.08), lineWidth: 0.5)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3)
                                                    .stroke(Color.primary, lineWidth: isSelected(day) ? 1.5 : 0)
                                            )
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                guard !day.isFuture else { return }
                                                withAnimation(.easeOut(duration: 0.15)) {
                                                    selectedDay = isSelected(day) ? nil : day.date
                                                }
                                            }
                                            .accessibilityLabel(accessibilityText(for: day))
                                    }
                                }
                                .id(index)
                            }
                        }
                    }
                    .onAppear {
                        scrollToLatestWeek(with: proxy)
                    }
                    .onChange(of: weeks.count) {
                        scrollToLatestWeek(with: proxy)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Text(L10n.text("Moins", "Less"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                ForEach(0..<4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(legendColor(for: level))
                        .frame(width: 12, height: 12)
                }
                Text(L10n.text("Plus", "More"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }

            selectedDayDetail
        }
    }

    private func isSelected(_ day: EncounterViewModel.DailyActivityPoint) -> Bool {
        guard let selectedDay else { return false }
        return Calendar.current.isDate(day.date, inSameDayAs: selectedDay)
    }

    private func scrollToLatestWeek(with proxy: ScrollViewProxy) {
        guard !weeks.isEmpty else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(weeks.count - 1, anchor: .trailing)
        }
    }

    private func weekNumberText(for week: [EncounterViewModel.DailyActivityPoint]) -> String {
        guard let date = week.first?.date else { return "" }
        return "\(Calendar.current.component(.weekOfYear, from: date))"
    }

    private func color(for day: EncounterViewModel.DailyActivityPoint) -> Color {
        guard !day.isFuture else {
            return Color(.systemGray6).opacity(0.45)
        }

        let count = day.count
        guard count > 0 else {
            return Color(.systemGray6)
        }

        let ratio = Double(count) / Double(maxCount)
        switch ratio {
        case ..<0.34:
            return Color.themeAccent.opacity(0.35)
        case ..<0.67:
            return Color.themeAccent.opacity(0.65)
        default:
            return Color.themeAccent
        }
    }

    private func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter.string(from: date)
    }

    private func legendColor(for level: Int) -> Color {
        switch level {
        case 0: return Color(.systemGray6)
        case 1: return Color.themeAccent.opacity(0.35)
        case 2: return Color.themeAccent.opacity(0.65)
        default: return Color.themeAccent
        }
    }

    private func accessibilityText(for day: EncounterViewModel.DailyActivityPoint) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.dateStyle = .medium
        if day.isFuture {
            return L10n.text(
                "Jour futur : \(formatter.string(from: day.date))",
                "Future day: \(formatter.string(from: day.date))"
            )
        }

        return L10n.text(
            "\(day.count) rencontre(s) le \(formatter.string(from: day.date))",
            "\(day.count) encounter(s) on \(formatter.string(from: day.date))"
        )
    }
}

private func statsColor(for type: EncounterType) -> Color {
    switch type {
    case .body: return .themeAccent
    case .preli: return .themePink
    case .kiss: return .blue
    }
}

private func shortTitle(for type: EncounterType) -> String {
    switch type {
    case .body: return "Body"
    case .preli: return "Preli"
    case .kiss: return "Kiss"
    }
}


// MARK: - Insights

struct StatsInsights {
    let encounters: [Encounter]
    private let calendar = Calendar.current

    init(encounters: [Encounter]) { self.encounters = encounters }

    var daysSinceLast: Int? {
        guard let last = encounters.map(\.date).max() else { return nil }
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: Date())).day ?? 0)
    }

    var perMonth: Double? {
        guard let first = encounters.map(\.date).min() else { return nil }
        let months = max(1, calendar.dateComponents([.month], from: first, to: Date()).month ?? 0)
        return Double(encounters.count) / Double(months)
    }

    var bestMonth: (date: Date, count: Int)? {
        let grouped = Dictionary(grouping: encounters) { e -> Date in
            calendar.date(from: calendar.dateComponents([.year, .month], from: e.date)) ?? e.date
        }
        guard let best = grouped.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return (best.key, best.value.count)
    }

    /// Comptes par jour de semaine, dans l'ordre du calendrier de l'utilisateur.
    var weekdayCounts: [Int] {
        var counts = Array(repeating: 0, count: 7)
        for e in encounters {
            let weekday = calendar.component(.weekday, from: e.date) - 1
            let index = (weekday - (calendar.firstWeekday - 1) + 7) % 7
            counts[index] += 1
        }
        return counts
    }

    var meetAgainPercent: Int? {
        guard !encounters.isEmpty else { return nil }
        let yes = encounters.filter(\.wouldMeetAgain).count
        return Int((Double(yes) / Double(encounters.count) * 100).rounded())
    }

    var thisMonthCount: Int {
        encounters.filter { calendar.isDate($0.date, equalTo: Date(), toGranularity: .month) }.count
    }

    /// Personnes revues : au moins deux rencontres avec la même personne.
    var repeatPeople: Int {
        Dictionary(grouping: encounters.compactMap(\.personId), by: { $0 }).values.filter { $0.count >= 2 }.count
    }

    var longestGapDays: Int? {
        let days = Set(encounters.map { calendar.startOfDay(for: $0.date) }).sorted()
        guard days.count >= 2 else { return nil }
        return zip(days, days.dropFirst()).map { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }.max()
    }

    var topCities: [(city: String, count: Int)] {
        CityNormalizer.top(encounters.map(\.city), limit: 3)
    }
}

struct WeekdayBarsView: View {
    let counts: [Int]

    private var labels: [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        let symbols = formatter.shortWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        let start = min(max(0, Calendar.current.firstWeekday - 1), symbols.count - 1)
        return Array(symbols[start...]) + Array(symbols[..<start])
    }

    var body: some View {
        let maxCount = max(1, counts.max() ?? 0)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                VStack(spacing: 6) {
                    Text(count > 0 ? "\(count)" : "")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(height: 12)
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(.systemGray6))
                            .frame(height: 90)
                        RoundedRectangle(cornerRadius: 6)
                            .fill(count == counts.max() && count > 0 ? Color.themeAccent : Color.themeAccent.opacity(0.45))
                            .frame(height: max(count > 0 ? 5 : 0, 90 * CGFloat(count) / CGFloat(maxCount)))
                    }
                    Text(labels[index].prefix(3).capitalized)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}


// MARK: - Insight tile (centré, hauteur fixe)
struct InsightTile: View {
    let icon: String
    let color: Color
    let value: String
    let label: String
    var detail: String = " "

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(detail)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 86)
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .background(Color.themeSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.themeSilver.opacity(0.25), lineWidth: 1)
        )
        .cornerRadius(14)
    }
}
