import SwiftUI
import UIKit
import AVFoundation
import LocalAuthentication
import Photos
import UniformTypeIdentifiers

struct ProfileView: View {
    @AppStorage(RatingCriterion.storageKey) private var ratingCriteriaRaw: String = ""
    @State private var showNoteImport = false
    @AppStorage(RatingCriterion.autoOverallKey) private var autoOverall = false
    @EnvironmentObject var vm: EncounterViewModel
    @EnvironmentObject private var session: SessionCoordinator
    @EnvironmentObject private var sync: SyncCoordinator
    @EnvironmentObject private var social: SocialCoordinator
    @State private var showRestorePrevious = false

    @AppStorage("profile.firstName") var firstName: String = ""
    @AppStorage("profile.birthDate") var birthDateTimestamp: Double = Date().addingTimeInterval(-25 * 365.25 * 24 * 60 * 60).timeIntervalSince1970
    @AppStorage("profile.gender") var gender: String = "Non précisé"
    @AppStorage("profile.city") var city: String = ""
    @AppStorage("profile.bio") var bio: String = ""
    @AppStorage("profile.imageBase64") var imageBase64: String = ""
    @AppStorage("profile.customEmoji") var customEmoji: String = ""
    @AppStorage("profile.customEmojiBgHex") var customEmojiBgHex: String = "#C084FC"

    @State private var showDeleteAll = false
    @AppStorage("settings.theme") var theme: String = "sombre"
    @AppStorage("settings.biometricLock") private var biometricLock: Bool = false
    @AppStorage("settings.authenticationMethod") private var authenticationMethodRaw: String = AppAuthenticationMethod.biometry.rawValue
    @AppStorage("settings.autolockSeconds") private var autoLockSeconds: Int = 0
    @AppStorage("settings.privacyMode") private var privacyMode: Bool = false
    @AppStorage("settings.privacyShield") private var privacyShield: Bool = false
    @AppStorage("settings.language") var languageRaw: String = AppLanguage.french.rawValue
    @State private var photoAccessAlertMessage = ""
    @State private var showPhotoAccessAlert = false
    @State private var supportedBiometryType: LABiometryType = .none
    @State private var availableAuthenticationMethods: [AppAuthenticationMethod] = []
    @State private var showPasscodeSetup = false
    @State private var newPasscode = ""
    @State private var confirmPasscode = ""
    @State private var passcodeSetupError = ""
    @State private var enableLockAfterPasscodeSetup = false
    @State private var hasAppPasscode = AppPasscodeStore.hasPasscode
    @State var showBackupShareSheet = false
    @State var showBackupImporter = false
    @State var showImportConfirmation = false
    @State var backupShareItems: [Any] = []
    @State var pendingImportBackup: BodyXTransferFile?
    @State var backupAlertTitle = ""
    @State var backupErrorMessage = ""
    @State var showBackupError = false

    let genders = ["Non précisé", "Femme", "Homme", "Non-binaire", "Autre"]
    private var firstNameBinding: Binding<String> {
        Binding(
            get: { firstName },
            set: { firstName = InputSanitizer.cleanSingleLine($0, maxLength: 60) }
        )
    }

    private var cityBinding: Binding<String> {
        Binding(
            get: { city },
            set: { city = InputSanitizer.cleanSingleLine($0, maxLength: 80) }
        )
    }

    private var bioBinding: Binding<String> {
        Binding(
            get: { bio },
            set: { bio = InputSanitizer.cleanMultiLine($0, maxLength: 500) }
        )
    }
    
    private var birthDateBinding: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: birthDateTimestamp) },
            set: { birthDateTimestamp = $0.timeIntervalSince1970 }
        )
    }
    
    var computedAge: Int {
        let calendar = Calendar.current
        let birthDate = Date(timeIntervalSince1970: birthDateTimestamp)
        let years = calendar.dateComponents([.year], from: birthDate, to: Date()).year ?? 0
        return max(0, years)
    }

    private var biometricLockBinding: Binding<Bool> {
        Binding(
            get: { biometricLock },
            set: { enabled in
                if enabled {
                    refreshAuthenticationMethods()
                    requestLockActivation()
                } else {
                    biometricLock = false
                }
            }
        )
    }

    private var authenticationMethodBinding: Binding<AppAuthenticationMethod> {
        Binding(
            get: { authenticationMethod },
            set: { method in
                authenticationMethodRaw = method.rawValue
                if biometricLock {
                    requestLockActivation()
                }
            }
        )
    }

    private var newPasscodeBinding: Binding<String> {
        Binding(
            get: { newPasscode },
            set: { newPasscode = AppPasscodeStore.normalized($0) }
        )
    }

    private var confirmPasscodeBinding: Binding<String> {
        Binding(
            get: { confirmPasscode },
            set: { confirmPasscode = AppPasscodeStore.normalized($0) }
        )
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: languageRaw) ?? .french },
            set: { languageRaw = $0.rawValue }
        )
    }

    func profileGenderLabel(_ value: String) -> String {
        switch value {
        case "Non précisé": return L10n.text("Non précisé", "Not specified")
        case "Femme": return L10n.text("Femme", "Woman")
        case "Homme": return L10n.text("Homme", "Man")
        case "Non-binaire": return L10n.text("Non-binaire", "Non-binary")
        case "Autre": return L10n.text("Autre", "Other")
        default: return value
        }
    }
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        ProfilePhotoControl(initials: avatarInitials) {
                            AvatarView(
                                initials: avatarInitials,
                                gender: nil,
                                photoDataBase64: imageBase64,
                                customEmoji: customEmoji,
                                customEmojiBackgroundHex: customEmojiBgHex,
                                size: 108,
                                respectsPrivacyMode: false
                            )
                        }

                        VStack(spacing: 4) {
                            Text(!firstName.isEmpty ? firstName
                                 : (social.profile?.title ?? L10n.text("Mon profil", "My profile")))
                                .font(.title3.bold())
                            if let handle = social.profile?.username {
                                Text("@" + handle)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                            Text(L10n.text(
                                "\(vm.totalCount) rencontre\(vm.totalCount > 1 ? "s" : "") enregistrée\(vm.totalCount > 1 ? "s" : "")",
                                "\(vm.totalCount) saved encounter\(vm.totalCount == 1 ? "" : "s")"
                            ))
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }


                Section {
                    hubLink("person.text.rectangle.fill", .themeAccent, L10n.text("Mes informations", "My information"),
                            L10n.text("Prénom, âge, ville, bio", "Name, age, city, bio")) { infoPage }
                    hubLink("person.crop.circle.fill", .blue, L10n.text("Compte et synchronisation", "Account & sync"),
                            session.state.account?.email ?? L10n.text("Connexion, synchro chiffrée", "Sign in, encrypted sync")) { accountPage }
                    hubLink("lock.shield.fill", .green, L10n.text("Sécurité et confidentialité", "Security & privacy"),
                            L10n.text("Verrouillage, mode discret", "Lock, discreet mode")) { securityPage }
                    hubLink("star.leadinghalf.filled", .yellow, L10n.text("Notation", "Ratings"),
                            L10n.text("Critères d'une rencontre", "Encounter criteria")) { ratingPage }
                    hubLink("paintbrush.fill", .orange, L10n.text("Apparence et langue", "Appearance & language"),
                            L10n.text("Thème, langue", "Theme, language")) { appearancePage }
                    hubLink("externaldrive.fill", .gray, L10n.text("Mes données", "My data"),
                            L10n.text("Sauvegarde, export, suppression", "Backup, export, deletion")) { dataPage }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L10n.text("Profil", "Profile"))
            .onAppear {
                refreshAuthenticationMethods()
            }
        }
            .sheet(isPresented: $showNoteImport) {
                NoteImportView(onBodyXNote: { text in
                    // Une note exportée par Body X : même procédure que « Restaurer depuis un fichier » (avec confirmation).
                    do {
                        let file = try parseReadableBackupNote(data: Data(text.utf8))
                        pendingImportBackup = file
                        showNoteImport = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showImportConfirmation = true }
                    } catch {
                        showBackupAlert(title: L10n.text("Import impossible", "Import unavailable"),
                                        message: backupImportErrorMessage(from: error))
                    }
                })
            }
            .sheet(isPresented: $showPasscodeSetup) {
                passcodeSetupSheet
            }
            .sheet(isPresented: $showBackupShareSheet, onDismiss: {
                backupShareItems = []
            }) {
                if !backupShareItems.isEmpty {
                    ActivityShareSheet(activityItems: backupShareItems)
                }
            }
            .fileImporter(
                isPresented: $showBackupImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                handleBackupImport(result)
            }
            .alert(L10n.text("Restaurer la sauvegarde précédente ?", "Restore previous backup?"), isPresented: $showRestorePrevious) {
                Button(L10n.text("Restaurer", "Restore")) { vm.restoreAutomaticRecoveryBackup() }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            } message: {
                Text(L10n.text("Ton journal actuel est sauvegardé avant.", "Your current journal is backed up first."))
            }
            .alert(L10n.text("Tout supprimer ?", "Delete everything?"), isPresented: $showDeleteAll) {
                Button(L10n.text("Supprimer", "Delete"), role: .destructive) {
                    showDeleteAll = false
                    Task { @MainActor in
                        await Task.yield()
                        vm.clearAll()
                    }
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            } message: {
                Text(L10n.text("Cette action est irréversible.", "This action cannot be undone."))
            }
            .alert(L10n.text("Accès requis", "Access required"), isPresented: $showPhotoAccessAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(photoAccessAlertMessage)
            }
            .alert(backupAlertTitle, isPresented: $showBackupError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backupErrorMessage)
            }
            .alert(L10n.text("Récupérer cette sauvegarde ?", "Restore this backup?"), isPresented: $showImportConfirmation) {
                Button(L10n.text("Remplacer", "Replace"), role: .destructive) {
                    restorePendingBackup()
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {
                    pendingImportBackup = nil
                }
            } message: {
                Text(importConfirmationMessage)
            }
    }

    // MARK: - Menu du profil

    private func hubLink<Destination: View>(_ icon: String, _ color: Color, _ title: String, _ subtitle: String,
                                            @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    Text(subtitle).font(.footnote).foregroundColor(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 3)
        }
    }

    private var infoPage: some View {
        List {
                Section(L10n.text("Informations", "Information")) {
                    TextField(L10n.text("Prénom", "First name"), text: firstNameBinding)
                    
                    DatePicker(
                        L10n.text("Date de naissance", "Date of birth"),
                        selection: birthDateBinding,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .environment(\.locale, Locale(identifier: AppLanguage.current.localeIdentifier))
                    
                    HStack {
                        Text(L10n.text("Âge", "Age"))
                        Spacer()
                        Text(L10n.text("\(computedAge) ans", "\(computedAge) years old"))
                            .foregroundColor(.secondary)
                    }

                    Picker(L10n.text("Genre", "Gender"), selection: $gender) {
                        ForEach(genders, id: \.self) { g in
                            Text(profileGenderLabel(g)).tag(g)
                        }
                    }

                    TextField(L10n.text("Ville", "City"), text: cityBinding)
                }

                Section("Bio") {
                    TextEditor(text: bioBinding)
                        .frame(minHeight: 90)
                }

        }
        .navigationTitle(L10n.text("Mes informations", "My information"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var accountPage: some View {
        List {
            AccountSectionView()
        }
        .navigationTitle(L10n.text("Compte", "Account"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var securityPage: some View {
        List {
            Section(L10n.text("Verrouillage", "Lock")) {
                    Toggle(L10n.text("Verrouiller l’app", "Lock app"), isOn: biometricLockBinding)
                        .tint(.themeAccent)

                    if !availableAuthenticationMethods.isEmpty {
                        Picker(L10n.text("Méthode", "Method"), selection: authenticationMethodBinding) {
                            ForEach(availableAuthenticationMethods) { method in
                                Label(
                                    method.title(for: supportedBiometryType),
                                    systemImage: method.icon(for: supportedBiometryType)
                                )
                                .tag(method)
                            }
                        }
                        .disabled(!biometricLock)
                    }

                    Button {
                        presentPasscodeSetup(enableLockAfterSetup: false)
                    } label: {
                        Label(
                            hasAppPasscode
                            ? L10n.text("Modifier le code Body X", "Change Body X code")
                            : L10n.text("Créer un code Body X", "Create Body X code"),
                            systemImage: "number.square.fill"
                        )
                    }
                    .foregroundColor(.themeAccent)

                    if biometricLock {
                        Picker(L10n.text("Verrouillage auto", "Auto-lock"), selection: $autoLockSeconds) {
                            Text(L10n.text("Immédiat", "Immediate")).tag(0)
                            Text(L10n.text("30 secondes", "30 seconds")).tag(30)
                            Text(L10n.text("1 minute", "1 minute")).tag(60)
                        }
                    }
            }
                Section(L10n.text("Confidentialité", "Privacy")) {
                    Toggle(L10n.text("Mode discret", "Discreet mode"), isOn: $privacyMode)
                        .tint(.themeAccent)

                    Toggle(L10n.text("Masquer l’aperçu iOS", "Hide iOS preview"), isOn: $privacyShield)
                        .tint(.themeAccent)

                    if privacyMode {
                        Label(L10n.text("Noms, photos et notes masqués.", "Names, photos and notes hidden."), systemImage: "eye.slash.fill")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section(L10n.text("Politique de confidentialité", "Privacy policy")) {
                    NavigationLink {
                        PrivacyPolicyView()
                    } label: {
                        Label(L10n.text("Voir la politique", "View policy"), systemImage: "hand.raised.fill")
                    }

                    Text(L10n.text("Données sur cet appareil. Exports en clair.", "Data stays on this device. Exports are plain text."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

        }
        .navigationTitle(L10n.text("Sécurité", "Security"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var ratingPage: some View {
        List {
            Section {
                Toggle(L10n.text("Note globale automatique", "Automatic overall rating"), isOn: $autoOverall)
                    .tint(.themeAccent)
            } footer: {
                Text(L10n.text("Moyenne des notes de la rencontre. Active le tri « Meilleure note » dans la liste.",
                               "Average of the encounter's ratings. Enables “Best rated” sorting in the list."))
            }

            Section {
                ForEach(RatingCriterion.allCases.filter { !(autoOverall && $0 == .overall) }) { criterion in
                    Toggle(isOn: Binding(
                        get: { RatingCriterion.enabled(ratingCriteriaRaw).contains(criterion) },
                        set: { on in
                            var current = Set(RatingCriterion.enabled(ratingCriteriaRaw))
                            if on { current.insert(criterion) } else if current.count > 1 { current.remove(criterion) }
                            ratingCriteriaRaw = RatingCriterion.serialize(current)
                        }
                    )) {
                        Text("\(criterion.emoji) \(criterion.title)")
                    }
                    .tint(.themeAccent)
                }
            } footer: {
                Text(L10n.text("Chaque critère est noté sur 10. Sans « Globale », la note est la moyenne.",
                               "Each criterion is rated out of 10. Without “Overall”, the rating is the average."))
            }
        }
        .navigationTitle(L10n.text("Notation", "Ratings"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var appearancePage: some View {
        List {
            Section {
                    Picker(L10n.text("Langue", "Language"), selection: languageBinding) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    }

                    Picker(L10n.text("Thème", "Theme"), selection: $theme) {
                        Text(L10n.text("Sombre", "Dark")).tag("sombre")
                        Text(L10n.text("Clair", "Light")).tag("light")
                    }
                    
            }
        }
        .navigationTitle(L10n.text("Apparence", "Appearance"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var avatarInitials: String {
        let source = !firstName.isEmpty ? firstName : (social.profile?.title ?? "")
        return source.isEmpty ? "?" : String(source.prefix(2)).uppercased()
    }

    private var dataPage: some View {
        List {
            Section {
                Button {
                    showRestorePrevious = true
                } label: {
                    Label(L10n.text("Restaurer la sauvegarde précédente", "Restore previous backup"),
                          systemImage: "clock.arrow.circlepath")
                }
                .foregroundColor(.themeAccent)
            } footer: {
                Text(L10n.text("Revient à l'état avant la dernière modification.", "Goes back to before the last change."))
            }
            Section {
                Button {
                    showNoteImport = true
                } label: {
                    Label(L10n.text("Importer depuis une note", "Import from a note"), systemImage: "note.text")
                }
                .foregroundColor(.themeAccent)
            }
                Section {
                    Button {
                        exportBackupNote()
                    } label: {
                        Label(L10n.text("Exporter en note lisible", "Export as readable note"), systemImage: "note.text.badge.plus")
                    }
                    .foregroundColor(.themeAccent)
                    .disabled(vm.encounters.isEmpty)
                } header: {
                    Text(L10n.text("Note", "Note"))
                } footer: {
                    Text(L10n.text("Texte mis en forme, à enregistrer dans Notes.", "Formatted text, to save in Notes."))
                }

                Section {
                    Button {
                        exportTransferFile()
                    } label: {
                        Label(L10n.text("Sauvegarde complète (fichier)", "Full backup (file)"), systemImage: "externaldrive.fill")
                    }
                    .foregroundColor(.themeAccent)
                    .disabled(vm.encounters.isEmpty)

                    Button {
                        showBackupImporter = true
                    } label: {
                        Label(L10n.text("Restaurer depuis un fichier", "Restore from file"), systemImage: "square.and.arrow.down")
                    }
                    .foregroundColor(.themeAccent)
                } header: {
                    Text(L10n.text("Sauvegarde", "Backup"))
                } footer: {
                    Text(L10n.text("Fichier technique, à garder en lieu sûr.", "Technical file, keep it somewhere safe."))
                }

                Section {
                    Button(role: .destructive) {
                        showDeleteAll = true
                    } label: {
                        Label(L10n.text("Supprimer toutes les entrées", "Delete all entries"), systemImage: "trash.fill")
                    }
                }
        }
        .navigationTitle(L10n.text("Mes données", "My data"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var passcodeSetupSheet: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(L10n.text("Code Body X", "Body X code"), text: newPasscodeBinding)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)

                    SecureField(L10n.text("Confirmer le code", "Confirm code"), text: confirmPasscodeBinding)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                } footer: {
                    Text(L10n.text(
                        "Choisis un code de \(AppPasscodeStore.minimumLength) à \(AppPasscodeStore.maximumLength) chiffres. Il servira à déverrouiller l’app sans Touch ID ni Face ID.",
                        "Choose a \(AppPasscodeStore.minimumLength) to \(AppPasscodeStore.maximumLength) digit code. It will unlock the app without Touch ID or Face ID."
                    ))
                }

                if !passcodeSetupError.isEmpty {
                    Section {
                        Text(passcodeSetupError)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(hasAppPasscode ? L10n.text("Modifier le code", "Change code") : L10n.text("Créer un code", "Create code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Annuler", "Cancel")) {
                        cancelPasscodeSetup()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        saveAppPasscode()
                    }
                    .disabled(newPasscode.count < AppPasscodeStore.minimumLength || confirmPasscode.isEmpty)
                }
            }
        }
    }

    private func requestLockActivation() {
        hasAppPasscode = AppPasscodeStore.hasPasscode

        guard hasAppPasscode else {
            biometricLock = false
            presentPasscodeSetup(enableLockAfterSetup: true)
            return
        }

        if authenticationMethod == .passcode {
            biometricLock = true
            return
        }

        requestBiometricLockActivation()
    }

    private func requestBiometricLockActivation() {
        guard !availableAuthenticationMethods.isEmpty else {
            biometricLock = false
            showPhotoAccessAlert(message: L10n.text(
                "Configure Face ID ou Touch ID dans Réglages iOS avant d’activer ce mode.",
                "Set up Face ID or Touch ID in iOS Settings before enabling this mode."
            ))
            return
        }

        let context = LAContext()
        context.localizedCancelTitle = L10n.text("Annuler", "Cancel")
        context.localizedFallbackTitle = L10n.text("Utiliser le code Body X", "Use Body X code")

        var error: NSError?

        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        guard context.biometryType != .faceID || hasFaceIDUsageDescription else {
            biometricLock = false
            showPhotoAccessAlert(message: L10n.text(
                "Ajoute Privacy - Face ID Usage Description dans le target Body X pour autoriser Face ID.",
                "Add Privacy - Face ID Usage Description to the Body X target to allow Face ID."
            ))
            return
        }

        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            biometricLock = false
            showPhotoAccessAlert(message: authenticationUnavailableMessage(from: error))
            return
        }

        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: L10n.text("Activer le verrouillage de Body X", "Enable Body X lock")) { success, error in
            Task { @MainActor in
                biometricLock = success
                if !success {
                    showPhotoAccessAlert(message: authenticationUnavailableMessage(from: error as NSError?))
                }
            }
        }
    }

    private func presentPasscodeSetup(enableLockAfterSetup: Bool) {
        newPasscode = ""
        confirmPasscode = ""
        passcodeSetupError = ""
        enableLockAfterPasscodeSetup = enableLockAfterSetup
        showPasscodeSetup = true
    }

    private func saveAppPasscode() {
        guard newPasscode.count >= AppPasscodeStore.minimumLength else {
            passcodeSetupError = L10n.text(
                "Le code doit contenir au moins \(AppPasscodeStore.minimumLength) chiffres.",
                "The code must contain at least \(AppPasscodeStore.minimumLength) digits."
            )
            return
        }

        guard newPasscode == confirmPasscode else {
            passcodeSetupError = L10n.text(
                "Les deux codes ne correspondent pas.",
                "The two codes do not match."
            )
            return
        }

        do {
            try AppPasscodeStore.set(newPasscode)
            hasAppPasscode = true
            showPasscodeSetup = false
            newPasscode = ""
            confirmPasscode = ""
            passcodeSetupError = ""

            if enableLockAfterPasscodeSetup {
                enableLockAfterPasscodeSetup = false
                biometricLock = true
                if authenticationMethod == .biometry {
                    requestBiometricLockActivation()
                }
            }
        } catch {
            passcodeSetupError = L10n.text(
                "Impossible d’enregistrer le code pour le moment.",
                "Unable to save the code right now."
            )
        }
    }

    private func cancelPasscodeSetup() {
        if enableLockAfterPasscodeSetup {
            biometricLock = false
        }
        enableLockAfterPasscodeSetup = false
        showPasscodeSetup = false
        newPasscode = ""
        confirmPasscode = ""
        passcodeSetupError = ""
    }

    private func showPhotoAccessAlert(message: String) {
        photoAccessAlertMessage = message
        showPhotoAccessAlert = true
    }

    private var authenticationMethod: AppAuthenticationMethod {
        AppAuthenticationMethod(rawValue: authenticationMethodRaw) ?? availableAuthenticationMethods.first ?? .passcode
    }

    private var hasFaceIDUsageDescription: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSFaceIDUsageDescription") is String
    }

    private func refreshAuthenticationMethods() {
        let context = LAContext()
        var biometricError: NSError?
        let canUseBiometry = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &biometricError)
        supportedBiometryType = context.biometryType

        var methods: [AppAuthenticationMethod] = []
        if canUseBiometry && (supportedBiometryType == .faceID || supportedBiometryType == .touchID) {
            methods.append(.biometry)
        }

        methods.append(.passcode)

        availableAuthenticationMethods = methods
        hasAppPasscode = AppPasscodeStore.hasPasscode

        if !methods.contains(authenticationMethod), let firstMethod = methods.first {
            authenticationMethodRaw = firstMethod.rawValue
        }
    }

    private func authenticationUnavailableMessage(from error: NSError?) -> String {
        switch error?.code {
        case LAError.biometryNotEnrolled.rawValue:
            return L10n.text(
                "Configure Face ID, Touch ID ou un code dans Réglages avant d’activer ce verrouillage.",
                "Set up Face ID, Touch ID, or a passcode in Settings before enabling this lock."
            )
        case LAError.biometryNotAvailable.rawValue:
            return L10n.text(
                "Face ID / Touch ID n’est pas disponible. Le code de l’appareil sera utilisé s’il est configuré.",
                "Face ID / Touch ID is not available. The device passcode will be used if configured."
            )
        case LAError.biometryLockout.rawValue:
            return L10n.text(
                "Face ID / Touch ID est temporairement bloqué. Utilise le code de l’appareil.",
                "Face ID / Touch ID is temporarily locked. Use the device passcode."
            )
        case LAError.passcodeNotSet.rawValue:
            return L10n.text(
                "Aucun code n’est configuré sur cet appareil.",
                "No passcode is configured on this device."
            )
        case LAError.userCancel.rawValue, LAError.systemCancel.rawValue, LAError.appCancel.rawValue:
            return L10n.text(
                "Authentification annulée. Le verrouillage n’a pas été activé.",
                "Authentication canceled. The lock was not enabled."
            )
        default:
            return L10n.text(
                "Impossible d’activer Face ID, Touch ID ou le code pour le moment.",
                "Unable to enable Face ID, Touch ID, or the code right now."
            )
        }
    }
}
