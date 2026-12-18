import SwiftUI
import MapKit

struct EncounterDetailView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @Environment(\.dismiss) var dismiss
    @AppStorage("settings.privacyMode") private var privacyMode = false

    var encounter: Encounter

    @State private var showEditSheet  = false
    @State private var showDeleteAlert = false
    @State private var showPersonHistory = false

    private var currentEncounter: Encounter {
        vm.encounters.first { $0.id == encounter.id } ?? encounter
    }

    private var displayName: String {
        privacyMode ? L10n.text("Personne masquée", "Hidden person") : currentEncounter.firstName
    }

    private var cityText: String {
        guard !currentEncounter.city.isEmpty else { return "" }
        return privacyMode ? L10n.text("Lieu masqué", "Hidden location") : currentEncounter.city
    }

    private var heroSubtitle: String {
        let parts = [currentEncounter.formattedDate, cityText].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    private var precisePlaceText: String {
        privacyMode ? L10n.text("Lieu précis masqué", "Precise location hidden") : currentEncounter.precisePlace
    }

    private var hasHiddenPrivateDetails: Bool {
        privacyMode && (!currentEncounter.tags.isEmpty || !currentEncounter.greenFlags.isEmpty || !currentEncounter.redFlags.isEmpty)
    }

    var body: some View {
        let encounter = currentEncounter

        NavigationStack {
            List {
                // MARK: Hero
                Section {
                    HStack(spacing: 14) {
                        AvatarView(
                            initials: encounter.initials,
                            gender: encounter.gender,
                            encounterType: encounter.primaryType,
                            photoDataBase64: encounter.photoDataBase64,
                            customEmoji: encounter.customEmoji,
                            customEmojiBackgroundHex: encounter.customEmojiBackgroundHex,
                            size: 72
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            Text(displayName)
                                .font(.title2.bold())
                            Text(heroSubtitle)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), alignment: .leading)], alignment: .leading, spacing: 6) {
                                ForEach(encounter.encounterTypes, id: \.self) { type in
                                    TypeChip(type: type)
                                }
                                if let ctx = encounter.context {
                                    DetailChip(text: ctx.localizedName, icon: ctx.icon)
                                }
                            }
                            if encounter.rating > 0 {
                                HStack(spacing: 8) {
                                    StarRatingView(rating: encounter.rating, size: 16, color: .yellow)
                                    Text("\(RatingScale.formatted(encounter.rating)) / 10")
                                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        Spacer()
                        if let gender = encounter.gender, !privacyMode {
                            Text(gender.localizedName)
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.avatarBG(for: gender))
                                .foregroundColor(Color.avatarFG(for: gender))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.vertical, 8)
                }

                if let scores = encounter.criteria, !scores.isEmpty {
                    Section(header: Text(L10n.text("Notes", "Ratings"))) {
                        ForEach(RatingCriterion.allCases.filter { (scores[$0.rawValue] ?? 0) > 0 }) { criterion in
                            let value = scores[criterion.rawValue] ?? 0
                            VStack(spacing: 6) {
                                HStack {
                                    Text("\(criterion.emoji) \(criterion.title)").font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    Text("\(RatingScale.number(value)) / 10").font(.system(size: 14, weight: .semibold).monospacedDigit())
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color(.systemGray5))
                                        Capsule().fill(Color.themeAccent).frame(width: geo.size.width * CGFloat(value / 10))
                                    }
                                }
                                .frame(height: 6)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                // MARK: Info Grid
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        InfoTile(icon: "calendar", label: "Date", value: encounter.formattedDate)
                        InfoTile(icon: "clock", label: L10n.text("Il y a", "Ago"), value: encounter.daysAgo)
                        InfoTile(icon: "mappin", label: L10n.text("Ville", "City"), value: cityText.isEmpty ? "—" : cityText)
                        if let ctx = encounter.context {
                            InfoTile(icon: ctx.icon, label: L10n.text("Contexte", "Context"), value: ctx.localizedName)
                        }
                        if let age = encounter.age, !privacyMode {
                            InfoTile(icon: "person.text.rectangle", label: L10n.text("Âge", "Age"), value: L10n.text("\(age) ans", "\(age) years old"))
                        }
                        if !encounter.precisePlace.isEmpty {
                            InfoTile(icon: "mappin.and.ellipse", label: L10n.text("Lieu précis", "Precise place"), value: precisePlaceText)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                
                // MARK: Criteria
                if encounter.outcome != nil || encounter.wouldMeetAgain {
                    Section(header: Text(L10n.text("Critères", "Criteria"))) {
                        VStack(alignment: .leading, spacing: 10) {
                            if let outcome = encounter.outcome {
                                DetailPill(
                                    icon: outcome.icon,
                                    title: L10n.text("Ressenti", "Feeling"),
                                    value: outcome.localizedName,
                                    tint: .themeAccent
                                )
                            }
                            if encounter.wouldMeetAgain {
                                DetailPill(
                                    icon: "heart.fill",
                                    title: L10n.text("Suite", "Next"),
                                    value: L10n.text("Tu souhaites revoir cette personne", "You want to meet this person again"),
                                    tint: .green
                                )
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                if !privacyMode && !encounter.tags.isEmpty {
                    Section(header: Text(L10n.text("Tags perso", "Personal tags"))) {
                        FlowWrapView(items: encounter.tags) { item in
                            TagChip(text: item, tint: .themeAccent.opacity(0.2))
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                if !privacyMode && (!encounter.greenFlags.isEmpty || !encounter.redFlags.isEmpty) {
                    Section(header: Text("Green / Red Flags")) {
                        VStack(alignment: .leading, spacing: 10) {
                            if !encounter.greenFlags.isEmpty {
                                Text("Green flags")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.green)
                                FlowWrapView(items: encounter.greenFlags) { item in
                                    TagChip(text: item, tint: .green.opacity(0.22))
                                }
                            }
                            if !encounter.redFlags.isEmpty {
                                Text("Red flags")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.red)
                                FlowWrapView(items: encounter.redFlags) { item in
                                    TagChip(text: item, tint: .red.opacity(0.22))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if hasHiddenPrivateDetails {
                    Section(header: Text(L10n.text("Données privées", "Private data"))) {
                        Label(L10n.text("Tags et flags masqués en mode discret", "Tags and flags hidden in discreet mode"), systemImage: "eye.slash.fill")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                // MARK: Mini Map
                if encounter.pinOnMap, let coord = encounter.coordinate {
                    Section(header: Text(L10n.text("Localisation", "Location"))) {
                        MiniMapView(coordinate: coord)
                            .frame(height: 140)
                            .cornerRadius(12)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }

                // MARK: Note
                if !encounter.note.isEmpty {
                    Section(header: Text(L10n.text("Mémo privé", "Private memo"))) {
                        if privacyMode {
                            Label(L10n.text("Note masquée en mode discret", "Note hidden in discreet mode"), systemImage: "eye.slash.fill")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .padding(.vertical, 4)
                        } else {
                            Text(encounter.note)
                                .font(.system(size: 15))
                                .foregroundColor(.primary)
                                .padding(.vertical, 4)
                        }
                    }
                }

                // MARK: Actions
                Section {
                    if encounter.personId != nil {
                        Button {
                            showPersonHistory = true
                        } label: {
                            Label(L10n.text("Voir l’historique de cette personne", "View this person's history"), systemImage: "clock.arrow.circlepath")
                        }
                        .foregroundColor(.themeAccent)
                    }
                    
                    Button {
                        showEditSheet = true
                    } label: {
                        Label(L10n.text("Modifier", "Edit"), systemImage: "pencil")
                    }
                    .foregroundColor(.blue)

                    Button(role: .destructive) {
                        showDeleteAlert = true
                    } label: {
                        Label(L10n.text("Supprimer cette entrée", "Delete this entry"), systemImage: "trash")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(L10n.text("Fermer", "Close")) { dismiss() }
                        .foregroundColor(.themeAccent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showEditSheet = true
                    } label: {
                        Text(L10n.text("Modifier", "Edit"))
                            .foregroundColor(.themeAccent)
                    }
                }
            }
            .alert(L10n.text("Supprimer ?", "Delete?"), isPresented: $showDeleteAlert) {
                Button(L10n.text("Supprimer", "Delete"), role: .destructive) {
                    vm.delete(encounter)
                    dismiss()
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            } message: {
                Text(L10n.text("Cette action est irréversible.", "This action cannot be undone."))
            }
            .sheet(isPresented: $showEditSheet) {
                AddEncounterView(editingEncounter: encounter)
            }
            .sheet(isPresented: $showPersonHistory) {
                if let personID = encounter.personId {
                    PersonHistoryView(personID: personID)
                }
            }
        }
    }
}

// MARK: - Info Tile
struct InfoTile: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
            }
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.themeSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.themeSilver.opacity(0.22), lineWidth: 1)
        )
        .cornerRadius(14)
    }
}

struct TypeChip: View {
    let type: EncounterType

    var body: some View {
        HStack(spacing: 5) {
            Text(type.emoji)
            Text(type.localizedName)
                .lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.themeAccent.opacity(0.2))
        .foregroundColor(.themeSilver)
        .clipShape(Capsule())
    }
}

struct DetailChip: View {
    let text: String
    let icon: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(text)
                .lineLimit(1)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.themeSurface)
        .overlay(
            Capsule().stroke(Color.themeSilver.opacity(0.2), lineWidth: 1)
        )
        .clipShape(Capsule())
    }
}

struct DetailPill: View {
    let icon: String
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.system(size: 14, weight: .medium))
            }
            Spacer()
        }
        .padding(10)
        .background(Color.themeSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.themeSilver.opacity(0.22), lineWidth: 1)
        )
        .cornerRadius(12)
    }
}

struct TagChip: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tint)
            .overlay(
                Capsule().stroke(Color.themeSilver.opacity(0.18), lineWidth: 1)
            )
            .clipShape(Capsule())
    }
}

struct FlowWrapView<Content: View>: View {
    let items: [String]
    let content: (String) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                content(item)
            }
        }
    }
}

// MARK: - Mini Map
struct MiniMapView: UIViewRepresentable {
    let coordinate: CLLocationCoordinate2D

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isUserInteractionEnabled = false
        map.layer.cornerRadius = 12
        let region = MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        map.setRegion(region, animated: false)
        let pin = MKPointAnnotation()
        pin.coordinate = coordinate
        map.addAnnotation(pin)
        return map
    }

    func updateUIView(_ uiView: MKMapView, context: Context) {}
}
