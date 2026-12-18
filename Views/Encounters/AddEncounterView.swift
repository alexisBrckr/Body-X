import SwiftUI
import Combine
import CoreLocation
import MapKit
import UIKit

struct AddEncounterView: View {
    @EnvironmentObject var vm: EncounterViewModel
    @Environment(\.dismiss) var dismiss

    // Edit mode
    var editingEncounter: Encounter?
    /// Lieu pré-rempli (ajout depuis la carte) : ville, adresse et coordonnées sont repris tels quels.
    var prefilledLocation: Encounter?

    // Form fields
    @State private var firstName: String = ""
    @State private var age: Int = 25
    @State private var date: Date = Date()
    @State private var gender: Gender? = .male
    @State private var context: EncounterContext? = nil
    @State private var selectedEncounterTypes: Set<EncounterType> = []
    @State private var city: String = ""
    @State private var precisePlace: String = ""
    @State private var rating: Double = 0
    @State private var criteriaScores: [String: Double] = [:]
    @AppStorage(RatingCriterion.storageKey) private var ratingCriteriaRaw: String = ""
    @AppStorage(RatingCriterion.autoOverallKey) private var autoOverall = false
    @State private var outcome: EncounterOutcome? = nil
    @State private var wouldMeetAgain: Bool = false
    @State private var note: String = ""
    @State private var pinOnMap: Bool = false
    @State private var photoDataBase64: String = ""
    @State private var customEmoji: String = ""
    @State private var customEmojiBackgroundColor: Color = Color(hex: "#C084FC")
    @State private var showPhotoSourceDialog = false
    @State private var showEmojiEditor = false
    @State private var showPhotoPicker = false
    @State private var photoSourceType: UIImagePickerController.SourceType = .photoLibrary
    @State private var greenFlagsInput: String = ""
    @State private var redFlagsInput: String = ""
    @State private var selectedLatitude: Double?
    @State private var selectedLongitude: Double?
    @StateObject private var addressAutocomplete = AddressAutocompleteService()
    @FocusState private var focusedField: FocusedField?
    @State private var isApplyingAddressSuggestion = false
    @State private var showPinPicker = false
    @State private var isResolvingLocation = false

    @State private var showValidation = false
    private var isEditing: Bool { editingEncounter != nil }
    private var isLinkingExistingPerson: Bool { !isEditing && personLinkMode == .existing }
    
    enum PersonLinkMode: String, CaseIterable {
        case new = "Nouvelle personne"
        case existing = "Personne existante"

        var title: String {
            switch self {
            case .new: return L10n.text("Nouvelle personne", "New person")
            case .existing: return L10n.text("Personne existante", "Existing person")
            }
        }
    }

    private enum FocusedField {
        case address
    }

    @State private var personLinkMode: PersonLinkMode = .new
    @State private var selectedExistingPersonID: UUID? = nil
    
    private let emojiSuggestions: [String] = ["😀","😎","🥰","😘","🤩","😈","🥳","🤍","🔥","✨","🌹","🦋","🍸","🎵","☕️","🌙"]
    private let emojiColorPresets: [Color] = [
        Color(hex: "#C084FC"), Color(hex: "#F472B6"), Color(hex: "#60A5FA"),
        Color(hex: "#34D399"), Color(hex: "#F59E0B"), Color(hex: "#F87171"),
        Color(hex: "#A3A3A3"), Color(hex: "#1F2937")
    ]
    private let encounterTypeOptions: [EncounterType] = [.body, .preli, .kiss]

    private var firstNameBinding: Binding<String> {
        Binding(
            get: { firstName },
            set: { firstName = InputSanitizer.cleanSingleLine($0, maxLength: 60) }
        )
    }

    private var cityBinding: Binding<String> {
        Binding(
            get: { city },
            set: {
                city = InputSanitizer.cleanSingleLine($0, maxLength: 80)
                selectedLatitude = nil
                selectedLongitude = nil
            }
        )
    }

    private var addressBinding: Binding<String> {
        Binding(
            get: { precisePlace },
            set: {
                precisePlace = InputSanitizer.cleanSingleLine($0, maxLength: 160)
                selectedLatitude = nil
                selectedLongitude = nil
            }
        )
    }

    private var greenFlagsBinding: Binding<String> {
        Binding(
            get: { greenFlagsInput },
            set: { greenFlagsInput = InputSanitizer.cleanSingleLine($0, maxLength: 250) }
        )
    }

    private var redFlagsBinding: Binding<String> {
        Binding(
            get: { redFlagsInput },
            set: { redFlagsInput = InputSanitizer.cleanSingleLine($0, maxLength: 250) }
        )
    }

    private var noteBinding: Binding<String> {
        Binding(
            get: { note },
            set: { note = InputSanitizer.cleanMultiLine($0, maxLength: 800) }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: Avatar Preview
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Button {
                                showPhotoSourceDialog = true
                            } label: {
                                AvatarView(
                                    initials: firstName.isEmpty ? "?" : String(firstName.prefix(2)).uppercased(),
                                    gender: gender,
                                    photoDataBase64: photoDataBase64,
                                    customEmoji: customEmoji,
                                    customEmojiBackgroundHex: customEmojiBackgroundColor.toHexString(),
                                    size: 72,
                                    respectsPrivacyMode: false
                                )
                            }
                            .buttonStyle(.plain)
                            
                            Text(L10n.text("Ajouter une photo", "Add a photo"))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            if !firstName.isEmpty {
                                Text(firstName)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                            }
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                    .padding(.vertical, 4)
                }

                // MARK: Identité
                Section(header: Text(L10n.text("Identité", "Identity"))) {
                    if !isEditing && !vm.personSummaries.isEmpty {
                        Picker(L10n.text("Lier la rencontre", "Link encounter"), selection: $personLinkMode) {
                            ForEach(PersonLinkMode.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        
                        if isLinkingExistingPerson {
                            Picker(L10n.text("Personne", "Person"), selection: $selectedExistingPersonID) {
                                Text(L10n.text("Choisir...", "Choose...")).tag(Optional<UUID>.none)
                                ForEach(vm.personSummaries) { person in
                                    Text(person.displayName).tag(Optional(person.id))
                                }
                            }
                            .onChange(of: selectedExistingPersonID) { _, newValue in
                                applyIdentityFromExistingPerson(newValue)
                            }
                        }
                    }
                    
                    TextField(L10n.text("Prénom ou surnom", "First name or nickname"), text: firstNameBinding)
                        .disabled(isLinkingExistingPerson)
                        .overlay(
                            showValidation && firstName.isEmpty
                            ? RoundedRectangle(cornerRadius: 6).stroke(Color.red, lineWidth: 1)
                            : nil
                        )
                    
                    Stepper(value: $age, in: 15...99) {
                        HStack {
                            Text(L10n.text("Âge", "Age"))
                            Spacer()
                            Text(L10n.text("\(age) ans", "\(age) years old"))
                                .foregroundColor(.secondary)
                        }
                    }
                    .disabled(isLinkingExistingPerson)

                    Picker(L10n.text("Genre", "Gender"), selection: $gender) {
                        ForEach(Gender.selectableCases, id: \.self) { g in
                            Text(g.localizedName).tag(Optional(g))
                        }
                    }
                    .disabled(isLinkingExistingPerson)
                }

                // MARK: Contexte
                Section(header: Text(L10n.text("Contexte", "Context"))) {
                    DatePicker(L10n.text("Date de la rencontre", "Encounter date"), selection: $date, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: AppLanguage.current.localeIdentifier))
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.text("Catégories", "Categories"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)

                        HStack(spacing: 8) {
                            ForEach(encounterTypeOptions, id: \.self) { type in
                                encounterTypeButton(for: type)
                            }
                        }

                        if showValidation && selectedEncounterTypes.isEmpty {
                            Text(L10n.text("Choisis au moins une catégorie.", "Choose at least one category."))
                                .font(.footnote)
                                .foregroundColor(.red)
                        }
                    }

                    Picker(L10n.text("Contexte", "Context"), selection: $context) {
                        Text(L10n.text("Non précisé", "Not specified")).tag(Optional<EncounterContext>.none)
                        ForEach(EncounterContext.allCases, id: \.self) { c in
                            Label(c.localizedName, systemImage: c.icon).tag(Optional(c))
                        }
                    }
                }

                // MARK: Lieu
                Section {
                    Toggle(isOn: $pinOnMap) {
                        Text(L10n.text("Afficher sur la map", "Show on map"))
                    }
                    .tint(.themeAccent)

                    HStack(spacing: 12) {
                        Image(systemName: "building.2.fill")
                            .foregroundColor(.themeAccent)
                            .frame(width: 22)
                        TextField(L10n.text("Ville", "City"), text: cityBinding)
                            .textContentType(.addressCity)
                            .onChange(of: city) { _, newValue in
                                guard !isApplyingAddressSuggestion else { return }
                                addressAutocomplete.updateQuery(precisePlace, cityHint: newValue)
                            }
                    }
                    .padding(.vertical, 4)

                    HStack(spacing: 12) {
                        Image(systemName: "signpost.right.fill")
                            .foregroundColor(.themeAccent)
                            .frame(width: 22)
                        TextField(L10n.text("Adresse, bar, lieu…", "Address, bar, place…"), text: addressBinding)
                            .focused($focusedField, equals: .address)
                            .textContentType(.fullStreetAddress)
                            .onChange(of: precisePlace) { _, newValue in
                                guard !isApplyingAddressSuggestion else { return }
                                addressAutocomplete.updateQuery(newValue, cityHint: city)
                            }
                    }
                    .padding(.vertical, 4)

                    if !addressAutocomplete.suggestions.isEmpty && !precisePlace.isEmpty {
                        ForEach(Array(addressAutocomplete.suggestions.prefix(5))) { suggestion in
                            Button {
                                applyAddressSuggestion(suggestion)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundColor(.themeAccent)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(suggestion.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        if !suggestion.subtitle.isEmpty {
                                            Text(suggestion.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if isResolvingLocation {
                        Label(L10n.text("Recherche de la position…", "Finding the position…"), systemImage: "location.magnifyingglass")
                            .font(.footnote).foregroundColor(.secondary)
                    } else if selectedLatitude != nil {
                        Label(L10n.text("Position enregistrée", "Position saved"), systemImage: "checkmark.circle.fill")
                            .font(.footnote).foregroundColor(.green)
                    } else if pinOnMap && !(precisePlace.isEmpty && city.isEmpty) && addressAutocomplete.suggestions.isEmpty {
                        Label(L10n.text("Adresse introuvable : place le point.", "Address not found: place the pin."),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundColor(.orange)
                    }

                    Button {
                        showPinPicker = true
                    } label: {
                        Label(selectedLatitude == nil ? L10n.text("Placer sur la carte", "Place on map")
                                                      : L10n.text("Modifier le point sur la carte", "Adjust pin on map"),
                              systemImage: "mappin.and.ellipse")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .tint(.themeAccent)
                } header: {
                    Text(L10n.text("Lieu", "Place"))
                }

                // MARK: Note
                Section {
                    ForEach(RatingCriterion.enabled(ratingCriteriaRaw).filter { !(autoOverall && $0 == .overall) }) { criterion in
                        CriterionSliderRow(criterion: criterion, value: Binding(
                            get: { criteriaScores[criterion.rawValue] ?? 0 },
                            set: { criteriaScores[criterion.rawValue] = $0 > 0 ? $0 : nil }
                        ))
                    }
                } header: {
                    HStack {
                        Text(L10n.text("Notes", "Ratings"))
                        Spacer()
                        let total = ratingFromScores()
                        if total > 0 {
                            Text("\(RatingScale.formatted(total)) / 10")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.themeAccent)
                        }
                    }
                }

                // MARK: Critères
                Section(header: Text(L10n.text("Critères", "Criteria"))) {
                    Picker(L10n.text("Ressenti", "Feeling"), selection: $outcome) {
                        Text(L10n.text("Non précisé", "Not specified")).tag(Optional<EncounterOutcome>.none)
                        ForEach(EncounterOutcome.allCases, id: \.self) { value in
                            Label(value.localizedName, systemImage: value.icon).tag(Optional(value))
                        }
                    }

                    Toggle(L10n.text("Je souhaite revoir cette personne", "I want to meet this person again"), isOn: $wouldMeetAgain)
                        .tint(.themeAccent)
                }
                // MARK: Flags
                Section(header: Text("Flags")) {
                    TextField("Green flags", text: greenFlagsBinding)
                    TextField("Red flags", text: redFlagsBinding)
                }

                // MARK: Mémo
                Section(header: Text(L10n.text("Mémo privé", "Private memo"))) {
                    TextEditor(text: noteBinding)
                        .frame(minHeight: 80)
                        .font(.system(size: 15))
                }
            }
            .navigationTitle(isEditing ? L10n.text("Modifier", "Edit") : L10n.text("Nouvelle entrée", "New entry"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(L10n.text("Annuler", "Cancel")) { dismiss() }
                        .foregroundColor(.themeAccent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isEditing ? L10n.text("Enregistrer", "Save") : L10n.text("Ajouter", "Add")) {
                        let missingExistingPerson = isLinkingExistingPerson && selectedExistingPersonID == nil
                        let missingEncounterType = selectedEncounterTypes.isEmpty
                        guard !firstName.isEmpty && !missingExistingPerson && !missingEncounterType else {
                            showValidation = true
                            return
                        }
                        saveEncounter()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.themeAccent)
                }
            }
            .onAppear { prefillIfEditing() }
            .sheet(isPresented: $showPinPicker) {
                MapPinPickerView(
                    initial: selectedLatitude.flatMap { lat in selectedLongitude.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } },
                    startQuery: [precisePlace, city].filter { !$0.isEmpty }.joined(separator: ", ")
                ) { coordinate in
                    isApplyingAddressSuggestion = true
                    selectedLatitude = coordinate.latitude
                    selectedLongitude = coordinate.longitude
                    pinOnMap = true
                    Task { @MainActor in
                        if let place = await PlaceResolver.reverse(coordinate) {
                            if city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let town = place.city {
                                city = InputSanitizer.cleanSingleLine(town, maxLength: 80)
                            }
                            if precisePlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let street = place.street {
                                precisePlace = InputSanitizer.cleanSingleLine(street, maxLength: 160)
                            }
                        }
                        await Task.yield()
                        isApplyingAddressSuggestion = false
                    }
                }
            }
            .sheet(isPresented: $showPhotoPicker) {
                ImagePicker(sourceType: photoSourceType, allowsEditing: true) { image in
                    if let data = image.jpegData(compressionQuality: 0.85) {
                        photoDataBase64 = data.base64EncodedString()
                    }
                }
            }
            .confirmationDialog(L10n.text("Photo de la rencontre", "Encounter photo"), isPresented: $showPhotoSourceDialog, titleVisibility: .visible) {
                Button(L10n.text("Choisir une photo", "Choose a photo")) {
                    photoSourceType = .photoLibrary
                    showPhotoPicker = true
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(L10n.text("Prendre une photo", "Take a photo")) {
                        photoSourceType = .camera
                        showPhotoPicker = true
                    }
                }
                Button(L10n.text("Personnaliser avec un emoji", "Customize with emoji")) {
                    showEmojiEditor = true
                }
                if !photoDataBase64.isEmpty {
                    Button(L10n.text("Supprimer la photo", "Delete photo"), role: .destructive) {
                        photoDataBase64 = ""
                    }
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            }
            .sheet(isPresented: $showEmojiEditor) {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 18) {
                            AvatarView(
                                initials: firstName.isEmpty ? "?" : String(firstName.prefix(2)).uppercased(),
                                gender: gender,
                                photoDataBase64: "",
                                customEmoji: customEmoji,
                                customEmojiBackgroundHex: customEmojiBackgroundColor.toHexString(),
                                size: 92,
                                respectsPrivacyMode: false
                            )
                            .padding(.top, 6)
                            
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Emoji")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.secondary)

                                TextField(L10n.text("Emoji personnalisé", "Custom emoji"), text: Binding(
                                    get: { customEmoji },
                                    set: { customEmoji = InputSanitizer.cleanEmoji($0) }
                                ))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 10) {
                                    ForEach(emojiSuggestions, id: \.self) { emoji in
                                        Button {
                                            customEmoji = InputSanitizer.cleanEmoji(emoji)
                                        } label: {
                                            Text(emoji)
                                                .font(.system(size: 24))
                                                .frame(width: 40, height: 40)
                                                .background(Color.themeSurface)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            
                            VStack(alignment: .leading, spacing: 10) {
                                Text(L10n.text("Couleur de fond", "Background color"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.secondary)
                                
                                HStack(spacing: 12) {
                                    ForEach(Array(emojiColorPresets.enumerated()), id: \.offset) { _, color in
                                        Button {
                                            customEmojiBackgroundColor = color
                                        } label: {
                                            Circle()
                                                .fill(color)
                                                .frame(width: 30, height: 30)
                                                .overlay(
                                                    Circle()
                                                        .stroke(
                                                            customEmojiBackgroundColor.toHexString() == color.toHexString()
                                                            ? Color.themeAccent : Color.clear,
                                                            lineWidth: 2
                                                        )
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                
                                ColorPicker(L10n.text("Personnalisée", "Custom"), selection: $customEmojiBackgroundColor, supportsOpacity: false)
                                    .font(.system(size: 13))
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom)
                    }
                    .navigationTitle(L10n.text("Avatar Emoji", "Emoji Avatar"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("OK") { showEmojiEditor = false }
                                .foregroundColor(.themeAccent)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers
    private func encounterTypeButton(for type: EncounterType) -> some View {
        let isSelected = selectedEncounterTypes.contains(type)
        let hasValidationError = showValidation && selectedEncounterTypes.isEmpty

        return Button {
            toggleEncounterType(type)
        } label: {
            VStack(spacing: 5) {
                Text(type.emoji)
                    .font(.system(size: 22))
                Text(encounterTypeShortTitle(type))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .foregroundColor(isSelected ? .white : .primary)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.themeAccent : Color.themeSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        hasValidationError ? Color.red : (isSelected ? Color.themeAccent : Color.themeSilver.opacity(0.35)),
                        lineWidth: hasValidationError || isSelected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(encounterTypeShortTitle(type))
    }

    private func toggleEncounterType(_ type: EncounterType) {
        if selectedEncounterTypes.contains(type) {
            selectedEncounterTypes.remove(type)
        } else {
            selectedEncounterTypes.insert(type)
        }
    }

    private func encounterTypeShortTitle(_ type: EncounterType) -> String {
        switch type {
        case .kiss: return "Kiss"
        case .preli: return "Preli"
        case .body: return "Body"
        }
    }

    private func prefillIfEditing() {
        if editingEncounter == nil, let place = prefilledLocation {
            isApplyingAddressSuggestion = true
            city = place.city
            precisePlace = place.precisePlace
            selectedLatitude = place.latitude
            selectedLongitude = place.longitude
            pinOnMap = true
            Task { @MainActor in
                await Task.yield()
                isApplyingAddressSuggestion = false
            }
            return
        }
        guard let e = editingEncounter else { return }
        selectedExistingPersonID = e.personId
        personLinkMode = .new
        firstName = e.firstName
        age = e.age ?? 25
        date      = e.date
        gender    = e.gender ?? .male
        context   = e.context
        selectedEncounterTypes = Set(e.encounterTypes)
        city      = e.city
        precisePlace = e.precisePlace
        rating    = e.rating
        // Ancienne rencontre sans critères : sa note globale devient le critère « Globale ».
        criteriaScores = e.criteria ?? (e.rating > 0 ? [RatingCriterion.overall.rawValue: e.rating * RatingScale.displayFactor] : [:])
        outcome = e.outcome
        wouldMeetAgain = e.wouldMeetAgain
        note      = e.note
        pinOnMap  = e.pinOnMap
        selectedLatitude = e.latitude
        selectedLongitude = e.longitude
        photoDataBase64 = e.photoDataBase64
        customEmoji = e.customEmoji
        customEmojiBackgroundColor = Color(hex: e.customEmojiBackgroundHex)
        greenFlagsInput = e.greenFlags.joined(separator: ", ")
        redFlagsInput = e.redFlags.joined(separator: ", ")
    }

    private func saveEncounter() {
        let orderedSelectedTypes = encounterTypeOptions.filter { selectedEncounterTypes.contains($0) }
        guard !orderedSelectedTypes.isEmpty else {
            showValidation = true
            return
        }

        let sanitizedFirstName = InputSanitizer.cleanSingleLine(firstName, maxLength: 60)
        let sanitizedCity = InputSanitizer.cleanSingleLine(city, maxLength: 80)
        let sanitizedPrecisePlace = InputSanitizer.cleanSingleLine(precisePlace, maxLength: 160)
        let sanitizedNote = InputSanitizer.cleanMultiLine(note, maxLength: 800)

        var encounter = Encounter(
            personId: resolvedPersonID(),
            firstName: sanitizedFirstName,
            age: age,
            date: date,
            gender: gender,
            context: context,
            city: sanitizedCity,
            rating: ratingFromScores(),
            note: sanitizedNote,
            pinOnMap: pinOnMap,
            precisePlace: sanitizedPrecisePlace,
            outcome: outcome,
            wouldMeetAgain: wouldMeetAgain,
        )
        var savedScores = criteriaScores
        if autoOverall, let average = RatingCriterion.average(of: savedScores) {
            savedScores[RatingCriterion.overall.rawValue] = (average * 2).rounded() / 2   // la globale suit la moyenne
        }
        encounter.criteria = savedScores.isEmpty ? nil : savedScores
        encounter.photoDataBase64 = photoDataBase64
        encounter.type = orderedSelectedTypes.first
        encounter.types = orderedSelectedTypes
        encounter.greenFlags = parseList(greenFlagsInput)
        encounter.redFlags = parseList(redFlagsInput)
        encounter.customEmoji = InputSanitizer.cleanEmoji(customEmoji)
        encounter.customEmojiBackgroundHex = customEmojiBackgroundColor.toHexString()
        if isLinkingExistingPerson, let personID = selectedExistingPersonID, let person = vm.person(for: personID) {
            encounter.firstName = person.firstName
            encounter.age = person.age
            encounter.gender = person.gender
            encounter.photoDataBase64 = person.photoDataBase64
            encounter.customEmoji = person.customEmoji
            encounter.customEmojiBackgroundHex = person.customEmojiBackgroundHex
        }
        if pinOnMap, let lat = selectedLatitude, let lon = selectedLongitude {
            encounter.latitude = lat
            encounter.longitude = lon
        }

        if isEditing {
            encounter.id = editingEncounter!.id
            if pinOnMap && encounter.latitude == nil && !geocodingQuery(for: encounter).isEmpty {
                geocodeAndUpdate(encounter)
            } else {
                vm.update(encounter)
            }
        } else {
            if pinOnMap && encounter.latitude == nil && !geocodingQuery(for: encounter).isEmpty {
                geocodeAndAdd(encounter)
            } else {
                vm.add(encounter)
            }
        }
    }

    private func geocodeAndAdd(_ encounter: Encounter) {
        Task { @MainActor in vm.add(await withCoordinates(encounter)) }
    }

    private func geocodeAndUpdate(_ encounter: Encounter) {
        Task { @MainActor in vm.update(await withCoordinates(encounter)) }
    }

    /// Cherche la position : adresse complète, puis recherche de lieux, puis la ville seule.
    /// La note vient des critères visibles ; les critères masqués dans le Profil ne la faussent pas
    /// (ils restent enregistrés, et servent seulement s'il n'y a aucune autre note).
    private func ratingFromScores() -> Double {
        if autoOverall {
            let visible = Set(RatingCriterion.enabled(ratingCriteriaRaw).map(\.rawValue))
            let shown = criteriaScores.filter { visible.contains($0.key) }
            if let average = RatingCriterion.average(of: shown) { return RatingScale.stored(fromTen: average) }
            if let average = RatingCriterion.average(of: criteriaScores) { return RatingScale.stored(fromTen: average) }
            // Ancienne rencontre sans autre note : on garde sa note existante plutôt que de l'effacer.
            return criteriaScores[RatingCriterion.overall.rawValue].map { RatingScale.stored(fromTen: $0) } ?? 0
        }
        let visible = Set(RatingCriterion.enabled(ratingCriteriaRaw).map(\.rawValue))
        let shown = criteriaScores.filter { visible.contains($0.key) }
        return RatingCriterion.storedRating(from: shown.isEmpty ? criteriaScores : shown)
    }

    private func withCoordinates(_ encounter: Encounter) async -> Encounter {
        var result = encounter
        let place = encounter.precisePlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let town = encounter.city.trimmingCharacters(in: .whitespacesAndNewlines)
        if let located = await PlaceResolver.locate(address: place, city: town) {
            result.latitude = located.coordinate.latitude
            result.longitude = located.coordinate.longitude
        }
        return result
    }

    private func geocodingQuery(for encounter: Encounter) -> String {
        let place = encounter.precisePlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let town = encounter.city.trimmingCharacters(in: .whitespacesAndNewlines)

        if place.isEmpty { return town }
        if town.isEmpty { return place }
        return "\(place), \(town)"
    }
    
    private func parseList(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { InputSanitizer.cleanSingleLine(String($0), maxLength: 40) }
            .filter { !$0.isEmpty }
    }
    
    private func resolvedPersonID() -> UUID {
        if isLinkingExistingPerson, let selectedExistingPersonID {
            return selectedExistingPersonID
        }
        if isEditing, let existingID = editingEncounter?.personId {
            return existingID
        }
        return UUID()
    }
    
    private func applyIdentityFromExistingPerson(_ personID: UUID?) {
        guard let personID, let person = vm.person(for: personID) else { return }
        firstName = InputSanitizer.cleanSingleLine(person.firstName, maxLength: 60)
        age = person.age ?? 25
        gender = person.gender ?? .male
        photoDataBase64 = person.photoDataBase64
        customEmoji = person.customEmoji
        customEmojiBackgroundColor = Color(hex: person.customEmojiBackgroundHex)
    }

    private func applyAddressSuggestion(_ suggestion: AddressSuggestion) {
        isApplyingAddressSuggestion = true
        focusedField = nil

        precisePlace = InputSanitizer.cleanSingleLine(suggestion.title, maxLength: 160)
        if city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            city = cityName(fromSuggestionSubtitle: suggestion.subtitle)
        }
        selectedLatitude = nil
        selectedLongitude = nil
        addressAutocomplete.clear()
        isResolvingLocation = true

        Task { @MainActor in
            if let resolved = await PlaceResolver.resolve(suggestion) {
                selectedLatitude = resolved.coordinate.latitude
                selectedLongitude = resolved.coordinate.longitude
                if let town = resolved.city, city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    city = InputSanitizer.cleanSingleLine(town, maxLength: 80)
                }
            }
            isResolvingLocation = false
            await Task.yield()
            isApplyingAddressSuggestion = false
        }
    }

    private func cityName(fromSuggestionSubtitle subtitle: String) -> String {
        let firstComponent = subtitle
            .split(separator: ",")
            .map { InputSanitizer.cleanSingleLine(String($0), maxLength: 80) }
            .first { !$0.isEmpty }

        return firstComponent ?? ""
    }
    
}
