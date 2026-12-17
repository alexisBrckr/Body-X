import SwiftUI

struct EncounterListView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @AppStorage("settings.theme") private var theme: String = "sombre"
    @State private var showAddSheet = false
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
        VStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vm.availableYears, id: \.self) { year in
                            let isSelected = vm.selectedYear == year
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) { vm.selectedYear = year }
                            } label: {
                                Text(year)
                                    .font(.system(size: 15, weight: .semibold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 16)
                                    .frame(height: 36)
                                    .background(isSelected ? Color.themeAccent : Color(.systemGray6), in: Capsule())
                                    .foregroundColor(isSelected ? .white : .primary)
                                    .fixedSize()
                            }
                            .buttonStyle(.plain)
                            .id(year)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .mask(
                    HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 24)
                    }
                )
                .onChange(of: vm.selectedYear) { _, year in
                    withAnimation { proxy.scrollTo(year, anchor: .center) }
                }
            }

            HStack {
                Text(L10n.encounterCount(vm.filteredEncounters.count))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)

                Spacer()

                Menu {
                    ForEach([
                        EncounterViewModel.SortOption.none,
                        .alphabetical,
                        .kiss,
                        .preli,
                        .body
                    ], id: \.self) { option in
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
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                        Text(vm.sortOption == .none ? L10n.text("Trier", "Sort") : vm.sortOption.label)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(
                        (vm.sortOption == .none ? Color(.systemGray6) : Color.themeAccent.opacity(0.18)),
                        in: Capsule()
                    )
                    .foregroundColor(vm.sortOption == .none ? .primary : .themeAccent)
                }
                .padding(.trailing, 16)
            }
            .padding(.leading, 16)
        }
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
