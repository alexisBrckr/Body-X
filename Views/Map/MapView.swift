import SwiftUI
import MapKit

// MARK: - Pin Annotation
struct EncounterAnnotation: Identifiable {
    let id: UUID
    let coordinate: CLLocationCoordinate2D
    let encounters: [Encounter]
    let latestEncounter: Encounter

    func count(for type: EncounterType) -> Int {
        encounters.filter { $0.hasType(type) }.count
    }
}

private struct EncounterCoordinateKey: Hashable {
    let latitude: Int
    let longitude: Int

    init(_ coordinate: CLLocationCoordinate2D) {
        latitude = Int((coordinate.latitude * 100_000).rounded())
        longitude = Int((coordinate.longitude * 100_000).rounded())
    }
}

struct EncounterMapView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @AppStorage("settings.privacyMode") private var privacyMode = false
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 46.5, longitude: 2.3),
            span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8)
        )
    )
    @State private var selectedPinID: UUID?
    @State private var detailEncounter: Encounter?
    @State private var selectedLocationGroup: EncounterAnnotation?
    @State private var addEncounterAnnotation: EncounterAnnotation?
    @State private var listRowHeight: CGFloat = 72
    @State private var mapDisplayStyle: MapDisplayStyle = .standard
    @State private var selectedTypeFilter: MapTypeFilter = .all
    @AppStorage("map.pinStyle") private var pinStyleRaw = PinStyle.photo.rawValue

    private var pinStyle: PinStyle { PinStyle(rawValue: pinStyleRaw) ?? .photo }

    /// Ce que montre chaque épingle de la carte.
    private enum PinStyle: String, CaseIterable, Identifiable {
        case photo, initials, type
        var id: String { rawValue }
        var title: String {
            switch self {
            case .photo: return L10n.text("Photos", "Photos")
            case .initials: return L10n.text("Initiales", "Initials")
            case .type: return L10n.text("Emoji du type", "Type emoji")
            }
        }
        var symbol: String {
            switch self {
            case .photo: return "person.crop.circle.fill"
            case .initials: return "textformat"
            case .type: return "flame.fill"
            }
        }
    }

    private enum MapDisplayStyle: String, CaseIterable {
        case standard = "standard"
        case satellite = "Satellite"

        var title: String {
            switch self {
            case .standard: return L10n.text("Plan", "Map")
            case .satellite: return L10n.text("Satellite", "Satellite")
            }
        }
    }

    private enum MapTypeFilter: String, CaseIterable, Identifiable {
        case all
        case body
        case preli
        case kiss

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return L10n.text("Toutes", "All")
            case .body: return EncounterType.body.localizedName
            case .preli: return EncounterType.preli.localizedName
            case .kiss: return EncounterType.kiss.localizedName
            }
        }

        var shortTitle: String {
            switch self {
            case .all: return L10n.text("Tous", "All")
            case .body: return "Body"
            case .preli: return "Preli"
            case .kiss: return "Kiss"
            }
        }

        var systemImage: String {
            switch self {
            case .all: return "mappin.and.ellipse"
            case .body: return EncounterType.body.icon
            case .preli: return EncounterType.preli.icon
            case .kiss: return EncounterType.kiss.icon
            }
        }

        var type: EncounterType? {
            switch self {
            case .all: return nil
            case .body: return .body
            case .preli: return .preli
            case .kiss: return .kiss
            }
        }

        func includes(_ encounter: Encounter) -> Bool {
            guard let type else { return true }
            return encounter.hasType(type)
        }
    }

    var annotations: [EncounterAnnotation] {
        let filteredEncounters = vm.mappableEncounters.filter { selectedTypeFilter.includes($0) }
        var groupedEncounters: [EncounterCoordinateKey: [Encounter]] = [:]
        for encounter in filteredEncounters {
            guard let coordinate = encounter.coordinate else { continue }
            groupedEncounters[EncounterCoordinateKey(coordinate), default: []].append(encounter)
        }

        return groupedEncounters.values.compactMap { encounters in
            let sortedEncounters = encounters.sorted { $0.date > $1.date }
            guard let latestEncounter = sortedEncounters.first,
                  let coordinate = latestEncounter.coordinate else { return nil }

            return EncounterAnnotation(
                id: latestEncounter.id,
                coordinate: coordinate,
                encounters: sortedEncounters,
                latestEncounter: latestEncounter
            )
        }
        .sorted { $0.latestEncounter.date > $1.latestEncounter.date }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                mapContent
                    .ignoresSafeArea(edges: .top)

                VStack {
                    mapControls
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .clearsFloatingTabBar()

                // Bottom card
                if let annotation = selectedAnnotation {
                    pinDetailCard(annotation: annotation)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, 8)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { fitRegionToAnnotations() }
            .onChange(of: vm.mappableEncounters.count) {
                clearSelectedPinIfHidden()
                fitRegionToAnnotations()
            }
            .onChange(of: selectedTypeFilter) {
                selectedPinID = nil
                fitRegionToAnnotations()
            }
            .sheet(item: $detailEncounter) { encounter in
                EncounterDetailView(encounter: encounter)
            }
            .sheet(item: $selectedLocationGroup) { annotation in
                MapLocationEncountersView(annotation: annotation)
            }
            .sheet(item: $addEncounterAnnotation) { annotation in
                AddEncounterView(prefilledLocation: annotation.latestEncounter)
            }
        }
    }

    private var mapControls: some View {
        HStack(spacing: 10) {
            filterMenu
            pinStyleMenu
            mapStyleControl
        }
    }

    private var pinStyleMenu: some View {
        Menu {
            ForEach(PinStyle.allCases) { style in
                Button { pinStyleRaw = style.rawValue } label: {
                    Label(style.title, systemImage: pinStyle == style ? "checkmark" : style.symbol)
                }
            }
        } label: {
            Image(systemName: pinStyle.symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 38, height: 38)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
        }
        .foregroundColor(.primary)
        .accessibilityLabel(L10n.text("Affichage des épingles", "Pin display"))
    }

    private var filterMenu: some View {
        Menu {
            ForEach(MapTypeFilter.allCases) { filter in
                Button {
                    selectedTypeFilter = filter
                } label: {
                    if selectedTypeFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Label(filter.title, systemImage: filter.systemImage)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text(selectedTypeFilter.shortTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
        }
        .foregroundColor(.primary)
    }

    private var mapContent: some View {
        swiftUIMap
            .mapStyle(mapDisplayStyle == .satellite ? .imagery : .standard)
    }

    private var swiftUIMap: some View {
        Map(position: $position) {
            ForEach(annotations) { pin in
                Annotation("", coordinate: pin.coordinate) {
                    pinView(for: pin)
                        .onTapGesture {
                            withAnimation(.spring()) {
                                selectedPinID = pin.id
                            }
                        }
                        .accessibilityLabel(L10n.text(
                            "Rencontre avec \(pin.latestEncounter.firstName), \(L10n.encounterCount(pin.encounters.count))",
                            "Encounter with \(pin.latestEncounter.firstName), \(L10n.encounterCount(pin.encounters.count))"
                        ))
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }

    private var mapStyleControl: some View {
        Picker(L10n.text("Style de carte", "Map style"), selection: $mapDisplayStyle) {
            ForEach(MapDisplayStyle.allCases, id: \.self) { style in
                Text(style.title).tag(style)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 240)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }

    // MARK: - Pin View
    private func pinView(for annotation: EncounterAnnotation) -> some View {
        let encounter = annotation.latestEncounter

        return pinFace(for: annotation, encounter: encounter)
        .overlay(alignment: .topTrailing) {
            if annotation.encounters.count > 1 {
                Text("\(annotation.encounters.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Color.themeAccent, in: Circle())
                    .offset(x: 7, y: -7)
            }
        }
        .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
        .scaleEffect(selectedPinID == annotation.id ? 1.2 : 1.0)
        .animation(.spring(response: 0.3), value: selectedPinID)
    }

    @ViewBuilder
    private func pinFace(for annotation: EncounterAnnotation, encounter: Encounter) -> some View {
        switch pinStyle {
        case .photo:
            AvatarView(
                initials: encounter.initials,
                gender: encounter.gender,
                encounterType: annotation.encounters.count == 1 ? encounter.primaryType : nil,
                photoDataBase64: encounter.photoDataBase64,
                customEmoji: encounter.customEmoji,
                customEmojiBackgroundHex: encounter.customEmojiBackgroundHex,
                size: 36
            )
        case .initials:
            AvatarView(initials: encounter.initials, gender: encounter.gender, size: 36)
        case .type:
            Text(encounter.primaryType.emoji)
                .font(.system(size: 18))
                .frame(width: 36, height: 36)
                .background(Color.themeSurface, in: Circle())
                .overlay(Circle().stroke(Color.themeSilver.opacity(0.35), lineWidth: 1))
        }
    }

    // MARK: - Bottom Card
    private func pinDetailCard(annotation: EncounterAnnotation) -> some View {
        let encounter = annotation.latestEncounter

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(locationTitle(for: encounter))
                        .font(.system(size: 15, weight: .semibold))
                    HStack(spacing: 8) {
                        Text(L10n.encounterCount(annotation.encounters.count))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        ForEach(EncounterType.allCases, id: \.self) { type in
                            let count = annotation.count(for: type)
                            if count > 0 {
                                Text("\(type.emoji) \(count)")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                    }
                }
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { selectedPinID = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.secondary)
                }
                .accessibilityLabel(L10n.text("Fermer", "Close"))
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(annotation.encounters) { item in
                        Button {
                            detailEncounter = item
                        } label: {
                            EncounterRowView(encounter: item)
                                .contentShape(Rectangle())
                                .background(
                                    GeometryReader { proxy in
                                        Color.clear.onAppear { listRowHeight = max(proxy.size.height, 1) }
                                    }
                                )
                        }
                        .buttonStyle(.plain)
                        if item.id != annotation.encounters.last?.id {
                            Divider()
                        }
                    }
                }
            }
            // 1 rencontre : petite carte. 2 ou 3 : la liste s'adapte. 4 et plus : 3 lignes visibles, on fait défiler.
            .frame(height: CGFloat(min(annotation.encounters.count, 3)) * (listRowHeight + 1))

            Button {
                addEncounterAnnotation = annotation
            } label: {
                Label(L10n.text("Ajouter une rencontre ici", "Add an encounter here"), systemImage: "plus.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.themeAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundColor(.themeAccent)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal)
    }

    private var selectedAnnotation: EncounterAnnotation? {
        guard let selectedPinID else { return nil }
        return annotations.first { $0.id == selectedPinID }
    }

    private func locationTitle(for encounter: Encounter) -> String {
        if privacyMode {
            return L10n.text("Lieu masqué", "Hidden location")
        }

        let place = encounter.precisePlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = encounter.city.trimmingCharacters(in: .whitespacesAndNewlines)
        if place.isEmpty { return city }
        if city.isEmpty { return place }
        return "\(place) · \(city)"
    }

    private func fitRegionToAnnotations() {
        let coordinates = annotations.map(\.coordinate)
        guard !coordinates.isEmpty else { return }

        var minLat = coordinates[0].latitude
        var maxLat = coordinates[0].latitude
        var minLon = coordinates[0].longitude
        var maxLon = coordinates[0].longitude

        for coord in coordinates.dropFirst() {
            minLat = min(minLat, coord.latitude)
            maxLat = max(maxLat, coord.latitude)
            minLon = min(minLon, coord.longitude)
            maxLon = max(maxLon, coord.longitude)
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: min(max((maxLat - minLat) * 1.6, 0.08), 160),
            longitudeDelta: min(max((maxLon - minLon) * 1.6, 0.08), 340)
        )

        withAnimation(.easeInOut(duration: 0.35)) {
            position = .region(MKCoordinateRegion(center: center, span: span))
        }
    }

    private func clearSelectedPinIfHidden() {
        guard let selectedPinID else { return }
        if !annotations.contains(where: { $0.id == selectedPinID }) {
            self.selectedPinID = nil
        }
    }
}

private struct MapLocationEncountersView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedEncounter: Encounter?
    @State private var showAddHere = false

    let annotation: EncounterAnnotation

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ForEach(EncounterType.allCases, id: \.self) { type in
                            let count = annotation.count(for: type)
                            if count > 0 {
                                VStack(spacing: 4) {
                                    Text(type.emoji)
                                    Text("\(count) \(shortTitle(for: type))")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }

                Section(L10n.text("Rencontres à cet endroit", "Encounters at this location")) {
                    ForEach(annotation.encounters) { encounter in
                        Button {
                            selectedEncounter = encounter
                        } label: {
                            EncounterRowView(encounter: encounter)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        showAddHere = true
                    } label: {
                        Label(L10n.text("Ajouter une rencontre ici", "Add an encounter here"), systemImage: "plus.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.themeAccent)
                    }
                }
            }
            .navigationTitle(L10n.encounterCount(annotation.encounters.count))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Fermer", "Close")) { dismiss() }
                }
            }
            .sheet(item: $selectedEncounter) { encounter in
                EncounterDetailView(encounter: encounter)
            }
            .sheet(isPresented: $showAddHere) {
                AddEncounterView(prefilledLocation: annotation.latestEncounter)
            }
        }
    }

    private func shortTitle(for type: EncounterType) -> String {
        switch type {
        case .body: return "Body"
        case .preli: return "Preli"
        case .kiss: return "Kiss"
        }
    }
}
