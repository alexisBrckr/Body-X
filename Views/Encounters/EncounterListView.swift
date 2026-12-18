import SwiftUI

struct EncounterListView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @AppStorage("settings.theme") private var theme: String = "sombre"
    @State private var showAddSheet = false
    @AppStorage(RatingCriterion.autoOverallKey) private var ratingSortEnabled = false
    @State private var selectedEncounter: Encounter?
    @State private var selectedPersonGroupID: UUID?
    
    private var searchBinding: Binding<String> {
        Binding(
            get: { vm.searchQuery },
            set: { vm.searchQuery = InputSanitizer.cleanSingleLine($0, maxLength: 60) }
        )
    }

    private var brandTitle: some View {
        HStack(spacing: 5) {
            Text("BODY")
                .font(.system(size: 23, weight: .black, design: .rounded))
                .tracking(1.2)
                .foregroundColor(.primary)

            Text("X")
                .font(.system(size: 17, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 29, height: 29)
                .background(listAccentColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Body X")
    }

    private var listAccentColor: Color {
        theme == "light" ? .themePink : .themeViolet
    }

    var body: some View {
        NavigationStack {
            Group {
                if vm.encounters.isEmpty {
                    emptyState
                } else {
                    listContent
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    brandTitle
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(.themeAccent)
                    }
                }
            }
            .searchable(text: searchBinding, prompt: L10n.text("Rechercher...", "Search..."))
            .sheet(isPresented: $showAddSheet) {
                AddEncounterView()
            }
            .sheet(item: $selectedEncounter) { encounter in
                EncounterDetailView(encounter: encounter)
            }
            .sheet(isPresented: Binding(
                get: { selectedPersonGroupID != nil },
                set: { if !$0 { selectedPersonGroupID = nil } }
            )) {
                if let personID = selectedPersonGroupID {
                    PersonEncounterPickerView(
                        personGroup: vm.alphabeticalPersonGroups.first(where: { $0.id == personID }),
                        onSelect: { encounter in
                            selectedPersonGroupID = nil
                            selectedEncounter = encounter
                        }
                    )
                }
            }
        }
    }

    // MARK: - Stats Header
    private var statsHeader: some View {
        HStack(spacing: 10) {
            StatPillView(value: "\(vm.bodyCount)", label: "Body")
            StatPillView(value: "\(vm.preliCount)", label: "Preli")
            StatPillView(value: "\(vm.kissCount)", label: "Kiss")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    // MARK: - Year Filter
    private var yearFilter: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.availableYears, id: \.self) { year in
                        Button {
                            vm.selectedYear = year
                        } label: {
                            Text(year)
                                .font(.system(size: 16, weight: .semibold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                                .background(vm.selectedYear == year ? Color.themeAccent : Color(.systemGray6))
                                .foregroundColor(vm.selectedYear == year ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.trailing, 20)
            }
            .mask(
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 20)
                }
            )

            Menu {
                ForEach([
                    EncounterViewModel.SortOption.none,
                    .alphabetical,
                    .kiss,
                    .preli,
                    .body
                ] + (ratingSortEnabled ? [.rating] : []), id: \.self) { option in
                    Button {
                        vm.sortOption = option
                    } label: {
                        if vm.sortOption == option {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down.circle")
                    .font(.system(size: 26, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .foregroundColor(.themeAccent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    // MARK: - List Content
    private var listContent: some View {
        List {
            Section {
                statsHeader
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                yearFilter
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if vm.sortOption == .none {
                ForEach(vm.groupedByYear, id: \.0) { year, list in
                    Section(header: Text(year).font(.system(size: 13, weight: .semibold)).foregroundColor(.secondary).textCase(.uppercase)) {
                        ForEach(list) { encounter in
                            Button {
                                selectedEncounter = encounter
                            } label: {
                                EncounterRowView(encounter: encounter)
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        }
                        .onDelete { offsets in
                            vm.delete(at: offsets, in: list)
                        }
                    }
                }
            } else if vm.sortOption == .alphabetical {
                Section {
                    ForEach(vm.alphabeticalPersonGroups) { group in
                        Button {
                            selectedPersonGroupID = group.id
                        } label: {
                            PersonGroupRowView(group: group)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
            } else {
                Section {
                    ForEach(vm.filteredEncounters) { encounter in
                        Button {
                            selectedEncounter = encounter
                        } label: {
                            EncounterRowView(encounter: encounter)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                    .onDelete { offsets in
                        vm.delete(at: offsets, in: vm.filteredEncounters)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Empty State
    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 56))
                .foregroundColor(.themeAccent.opacity(0.45))
            Text(L10n.text("Aucune entrée", "No entries"))
                .font(.title3.bold())
            Text(L10n.text("Appuie sur + pour ajouter ta première rencontre.", "Tap + to add your first encounter."))
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button(L10n.text("Ajouter", "Add")) { showAddSheet = true }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)
        }
        .padding()
    }
}
