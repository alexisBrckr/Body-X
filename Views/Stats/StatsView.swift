import SwiftUI

struct StatsView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @AppStorage("settings.privacyMode") private var privacyMode = false
    @State private var mode: StatsMode = .global
    @State private var selectedType: EncounterType = .body
    
    enum StatsMode: String, CaseIterable {
        case global
        case custom

        var title: String {
            switch self {
            case .global: return L10n.text("Global", "Global")
            case .custom: return L10n.text("Personnalisé", "Custom")
            }
        }
    }

    private var topCityValue: String {
        let value = mode == .global ? vm.topCity : vm.topCity(for: selectedType)
        guard value != "—" else { return value }
        return privacyMode ? L10n.text("Lieu masqué", "Hidden location") : value
    }

    private var averageRatingValue: String {
        mode == .global ? vm.averageRatingString : vm.averageRatingString(for: selectedType)
    }

    private func displayedRatingValues(for distribution: [Double: Int]) -> [Double] {
        RatingScale.descendingValues.filter { value in
            if value.truncatingRemainder(dividingBy: 1) == 0 {
                return value >= 1
            }

            return (distribution[value] ?? 0) > 0
        }
    }

    private var visibleTypes: [EncounterType] {
        mode == .global ? EncounterType.allCases : [selectedType]
    }

    private var monthlyPoints: [EncounterViewModel.MonthlyPoint] {
        vm.monthlySeries(type: mode == .global ? nil : selectedType)
    }

    /// Remonte jusqu'à la toute première rencontre (au moins 12 semaines, au plus 10 ans).
    private var activityWeeks: Int {
        guard let oldest = vm.encounters.map(\.date).min() else { return 12 }
        let weeks = Calendar.current.dateComponents([.weekOfYear], from: oldest, to: Date()).weekOfYear ?? 0
        return min(max(12, weeks + 2), 520)
    }

    private var heatmapEncounters: [Encounter] {
        let type = mode == .global ? nil : selectedType
        guard let type else { return vm.encounters }
        return vm.encounters.filter { $0.hasType(type) }
    }

    private var dailyActivityPoints: [EncounterViewModel.DailyActivityPoint] {
        vm.dailyActivity(lastWeeks: activityWeeks, type: mode == .global ? nil : selectedType)
    }

    private var insights: StatsInsights {
        StatsInsights(encounters: heatmapEncounters)
    }

    private func monthName(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: date).capitalized
    }

    private var uniquePeopleLabel: String {
        L10n.text("Personnes uniques", "Unique people")
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("Vue globale", "Overview"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 10) {
                            KPICard(icon: EncounterType.body.icon, color: .themeAccent, value: "\(vm.bodyCount)", label: "Body", emoji: EncounterType.body.emoji)
                            KPICard(icon: EncounterType.preli.icon, color: .themePink, value: "\(vm.preliCount)", label: "Preli", emoji: EncounterType.preli.emoji)
                            KPICard(icon: EncounterType.kiss.icon, color: .blue, value: "\(vm.kissCount)", label: "Kiss", emoji: EncounterType.kiss.emoji)
                        }
                        
                        Picker(L10n.text("Mode", "Mode"), selection: $mode) {
                            ForEach(StatsMode.allCases, id: \.self) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        
                        if mode == .custom {
                            Picker(L10n.text("Catégorie", "Category"), selection: $selectedType) {
                                ForEach(EncounterType.allCases, id: \.self) { type in
                                    Text("\(type.emoji) \(type.localizedName)").tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                }

                // MARK: - KPIs
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        KPICard(
                            icon: mode == .global ? "person.2.fill" : selectedType.icon,
                            color: .themeAccent,
                            value: mode == .global ? "\(vm.uniquePeopleCount)" : "\(vm.count(for: selectedType))",
                            label: mode == .global ? "Total" : selectedType.localizedName,
                            detail: mode == .global ? nil : uniquePeopleLabel,
                            emoji: mode == .global ? nil : selectedType.emoji
                        )
                        KPICard(icon: "calendar", color: .blue, value: mode == .global ? "\(vm.thisYearCount)" : "\(vm.thisYearCount(for: selectedType))", label: L10n.text("Cette année", "This year"))
                        KPICard(icon: "star.fill", color: .yellow, value: averageRatingValue, label: L10n.text("Note moy.", "Avg. rating"))
                        KPICard(icon: "mappin.circle.fill", color: .green, value: topCityValue, label: L10n.text("Ville #1", "Top city"))
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                // MARK: - Insights
                Section(header: Text(L10n.text("En un coup d'œil", "At a glance"))) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        InsightTile(icon: "clock.fill", color: .themeAccent,
                                    value: insights.daysSinceLast.map { $0 == 0 ? L10n.text("Aujourd'hui", "Today") : "\($0) j" } ?? "—",
                                    label: L10n.text("Dernière rencontre", "Last encounter"))
                        InsightTile(icon: "calendar", color: .blue,
                                    value: "\(insights.thisMonthCount)",
                                    label: L10n.text("Ce mois-ci", "This month"))
                        InsightTile(icon: "chart.line.uptrend.xyaxis", color: .green,
                                    value: insights.perMonth.map { String(format: "%.1f", $0) } ?? "—",
                                    label: L10n.text("Moyenne par mois", "Average per month"))
                        InsightTile(icon: "trophy.fill", color: .orange,
                                    value: insights.bestMonth.map { "\($0.count)" } ?? "—",
                                    label: L10n.text("Meilleur mois", "Best month"),
                                    detail: insights.bestMonth.map { monthName($0.date) } ?? " ")
                        InsightTile(icon: "pause.circle.fill", color: .gray,
                                    value: insights.longestGapDays.map { "\($0) j" } ?? "—",
                                    label: L10n.text("Plus longue pause", "Longest break"))
                        InsightTile(icon: "arrow.triangle.2.circlepath", color: .themePink,
                                    value: "\(insights.repeatPeople)",
                                    label: L10n.text("Personnes revues", "Seen again"),
                                    detail: L10n.text("2 rencontres ou plus", "2+ encounters"))
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                // MARK: - Weekdays
                Section(header: Text(L10n.text("Jours de la semaine", "Days of the week"))) {
                    WeekdayBarsView(counts: insights.weekdayCounts)
                        .padding(.vertical, 6)
                }

                // MARK: - Monthly trend
                Section(header: Text(L10n.text("Évolution", "Trend"))) {
                    MonthlyEvolutionChartView(points: monthlyPoints, visibleTypes: visibleTypes)
                        .padding(.vertical, 6)
                }

                // MARK: - Activity heatmap
                Section(header: Text(L10n.text("Activité", "Activity"))) {
                    ActivityHeatmapView(points: dailyActivityPoints, encounters: heatmapEncounters)
                        .padding(.vertical, 6)
                }

                // MARK: - Rating Distribution
                Section(header: Text(L10n.text("Distribution des notes", "Rating distribution"))) {
                    VStack(spacing: 10) {
                        let distribution = mode == .global ? vm.ratingDistribution : vm.ratingDistribution(for: selectedType)
                        ForEach(displayedRatingValues(for: distribution), id: \.self) { star in
                            let count = distribution[star] ?? 0
                            let max   = distribution.values.max() ?? 1
                            HStack(spacing: 10) {
                                Text("\(RatingScale.formatted(star))★")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .frame(width: 42, alignment: .leading)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color(.systemGray6))
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color.yellow)
                                            .frame(width: max > 0 ? geo.size.width * CGFloat(count) / CGFloat(max) : 0)
                                    }
                                }
                                .frame(height: 10)

                                Text("\(count)")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .frame(width: 20, alignment: .trailing)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                // MARK: - Top cities
                if !privacyMode, !insights.topCities.isEmpty {
                    Section(header: Text(L10n.text("Villes les plus fréquentes", "Top cities"))) {
                        ForEach(Array(insights.topCities.enumerated()), id: \.offset) { index, item in
                            HStack {
                                Text("\(index + 1)")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundColor(.themeAccent)
                                    .frame(width: 28)
                                Text(item.city)
                                    .font(.system(size: 15))
                                Spacer()
                                Text("\(item.count)")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                // MARK: - Context breakdown
                Section(header: Text(L10n.text("Par contexte", "By context"))) {
                    ForEach(mode == .global ? vm.contextDistribution : vm.contextDistribution(for: selectedType), id: \.0) { ctx, count in
                        HStack {
                            Image(systemName: ctx.icon)
                                .frame(width: 28)
                                .foregroundColor(.themeAccent)
                            Text(ctx.localizedName)
                                .font(.system(size: 15))
                            Spacer()
                            Text("\(count)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L10n.text("Statistiques", "Statistics"))
        }
    }
}
