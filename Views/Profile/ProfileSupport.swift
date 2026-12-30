import SwiftUI
import UIKit

struct BackupPersonGroup {
    let id: UUID
    let displayName: String
    let encounters: [Encounter]
}

struct BodyXTransferFile: Codable {
    let version: Int
    let createdAt: Date
    let profile: BodyXTransferProfile?
    let persons: [Person]?
    let encounters: [Encounter]
}

extension BodyXTransferFile {
    /// Clés du profil local (mêmes clés que les `@AppStorage` de ProfileView).
    static let profileDefaultsKeys = [
        "profile.firstName", "profile.birthDate", "profile.gender", "profile.city", "profile.bio",
        "profile.imageBase64", "profile.customEmoji", "profile.customEmojiBgHex"
    ]

    /// Fichier de transfert complet de l'appareil (profil lu dans les réglages locaux).
    static func current(persons: [Person], encounters: [Encounter], defaults: UserDefaults = .standard) -> BodyXTransferFile {
        let birth = defaults.object(forKey: "profile.birthDate") as? Double
            ?? Date().addingTimeInterval(-25 * 365.25 * 24 * 60 * 60).timeIntervalSince1970
        return BodyXTransferFile(
            version: 2,
            createdAt: Date(),
            profile: BodyXTransferProfile(
                firstName: defaults.string(forKey: "profile.firstName") ?? "",
                birthDateTimestamp: birth,
                gender: defaults.string(forKey: "profile.gender") ?? "Non précisé",
                city: defaults.string(forKey: "profile.city") ?? "",
                bio: defaults.string(forKey: "profile.bio") ?? "",
                imageBase64: defaults.string(forKey: "profile.imageBase64") ?? "",
                customEmoji: defaults.string(forKey: "profile.customEmoji") ?? "",
                customEmojiBgHex: defaults.string(forKey: "profile.customEmojiBgHex") ?? "#C084FC",
                languageRaw: defaults.string(forKey: "settings.language") ?? AppLanguage.french.rawValue,
                theme: defaults.string(forKey: "settings.theme") ?? "sombre"
            ),
            persons: persons,
            encounters: encounters.map { encounter in
                var normalized = encounter
                normalized.type = encounter.primaryType
                normalized.types = encounter.encounterTypes
                return normalized
            }
        )
    }

    /// Écrit le fichier dans le dossier temporaire (supprimé après le partage) et renvoie son URL.
    func writeTemporaryBackup(timestamp: String) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BodyX-Backup-\(timestamp).json")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

struct BodyXTransferProfile: Codable {
    let firstName: String
    let birthDateTimestamp: Double
    let gender: String
    let city: String
    let bio: String
    let imageBase64: String
    let customEmoji: String
    let customEmojiBgHex: String
    let languageRaw: String
    let theme: String
}

enum BackupImportError: Error {
    case emptyFile
    case noRestorableEncounters
    case unreadableFile

    var localizedMessage: String {
        switch self {
        case .emptyFile:
            return L10n.text(
                "Ce fichier est vide. Choisis le fichier JSON créé avec “Exporter les données”.",
                "This file is empty. Choose the JSON file created with “Export data”."
            )
        case .noRestorableEncounters:
            return L10n.text(
                "Cette note ne contient aucune rencontre exploitable. Choisis une note Body X complète ou le fichier JSON créé avec “Exporter les données”.",
                "This note does not contain any restorable encounters. Choose a complete Body X note or the JSON file created with “Export data”."
            )
        case .unreadableFile:
            return L10n.text(
                "Impossible de lire ce fichier. Vérifie qu’il est bien téléchargé dans Fichiers, puis réessaie.",
                "Unable to read this file. Make sure it is downloaded in Files, then try again."
            )
        }
    }
}

struct PrivacyPolicyView: View {
    var body: some View {
        List {
            Section {
                Text(L10n.text("Politique de confidentialité de BodyX", "BodyX Privacy Policy"))
                    .font(.headline)
                PrivacyPolicyText(L10n.text("Dernière mise à jour : 30 décembre 2026", "Last updated: December 30, 2026"))
                    .foregroundColor(.secondary)
            }

            Section("Introduction") {
                PrivacyPolicyText(L10n.text(
                    "BodyX respecte votre vie privée et s’engage à protéger vos données personnelles.",
                    "BodyX respects your privacy and is committed to protecting your personal data."
                ))
                PrivacyPolicyText(L10n.text(
                    "Cette politique de confidentialité explique quelles informations sont traitées lorsque vous utilisez l’application BodyX et comment celles-ci sont protégées.",
                    "This privacy policy explains what information is processed when you use the BodyX app and how it is protected."
                ))
                PrivacyPolicyText(L10n.text(
                    "En utilisant BodyX, vous acceptez les pratiques décrites dans cette politique.",
                    "By using BodyX, you accept the practices described in this policy."
                ))
            }

            Section(L10n.text("1. À propos de BodyX", "1. About BodyX")) {
                PrivacyPolicyText(L10n.text(
                    "BodyX est une application privée permettant aux utilisateurs de conserver un historique personnel de leurs relations et interactions intimes.",
                    "BodyX is a private app that lets users keep a personal history of their relationships and intimate interactions."
                ))
                PrivacyPolicyText(L10n.text(
                    "La confidentialité constitue un principe fondamental de la conception de l’application.",
                    "Privacy is a core principle in the design of the app."
                ))
            }

            Section(L10n.text("2. Données enregistrées", "2. Data saved in the app")) {
                PrivacyPolicyText(L10n.text(
                    "Les informations que vous saisissez dans BodyX (noms, surnoms, notes, dates, lieux, photos et autres informations personnelles) sont stockées sur votre appareil, chiffrées.",
                    "The information you enter in BodyX (names, nicknames, ratings, dates, places, photos and other personal information) is stored on your device, encrypted."
                ))
                PrivacyPolicyText(L10n.text(
                    "Sans compte, ces informations ne quittent jamais votre appareil et nous n’y avons aucun accès.",
                    "Without an account, this information never leaves your device and we have no access to it."
                ))
                PrivacyPolicyText(L10n.text(
                    "Nous ne pouvons pas consulter, analyser ou partager le contenu de votre journal.",
                    "We cannot view, analyze or share the content of your journal."
                ))
            }

            Section(L10n.text("3. Compte facultatif et synchronisation", "3. Optional account and sync")) {
                PrivacyPolicyText(L10n.text(
                    "Un compte est facultatif. Vous pouvez en créer un avec Apple, Google ou une adresse e-mail pour synchroniser votre journal entre vos appareils et utiliser la section Amis.",
                    "An account is optional. You can create one with Apple, Google or an email address to sync your journal across your devices and use the Friends section."
                ))
                PrivacyPolicyText(L10n.text(
                    "Lorsque la synchronisation est activée, votre journal est chiffré sur votre appareil avant d’être envoyé. La clé de chiffrement reste dans le trousseau iCloud de vos appareils et n’est jamais transmise à nos serveurs : nous ne pouvons pas lire votre journal. Si vous perdez à la fois vos appareils et votre code de récupération, vos données ne peuvent pas être récupérées.",
                    "When sync is on, your journal is encrypted on your device before it is sent. The encryption key stays in your devices’ iCloud Keychain and is never sent to our servers: we cannot read your journal. If you lose both your devices and your recovery code, your data cannot be recovered."
                ))
                PrivacyPolicyText(L10n.text(
                    "Pour fournir ce service, nous traitons : votre identifiant de compte et votre adresse e-mail (fournie par Apple, Google ou saisie par vous), ainsi que votre journal sous forme chiffrée. Ces données sont hébergées par Supabase, dans l’Union européenne (Paris).",
                    "To provide this service, we process: your account identifier and email address (provided by Apple, Google or entered by you), and your journal in encrypted form. This data is hosted by Supabase, in the European Union (Paris)."
                ))
                PrivacyPolicyText(L10n.text(
                    "Vous pouvez à tout moment vous déconnecter (votre journal reste sur l’appareil) ou supprimer votre compte et toutes les données associées depuis Profil > Compte.",
                    "You can sign out at any time (your journal stays on the device) or delete your account and all associated data from Profile > Account."
                ))
            }

            Section(L10n.text("4. Amis, statistiques et carte partagées", "4. Friends, shared statistics and map")) {
                PrivacyPolicyText(L10n.text(
                    "Pour utiliser la section Amis, vous créez un profil avec un pseudo, un nom affiché et, si vous le souhaitez, une photo. Ces informations sont visibles par les personnes qui vous trouvent par la recherche ou qui vous envoient une demande.",
                    "To use the Friends section, you create a profile with a username, a display name and, if you wish, a photo. This information is visible to people who find you through search or send you a request."
                ))
                PrivacyPolicyText(L10n.text(
                    "Rien n’est partagé par défaut. Pour chaque personne qui vous suit, vous choisissez séparément les statistiques agrégées (par exemple un nombre total ou une note moyenne) et, si vous le souhaitez, votre carte. Seules les personnes que vous avez acceptées voient ce que vous avez choisi pour elles. Aucun prénom, note, photo ni détail de rencontre n’est jamais partagé.",
                    "Nothing is shared by default. For each person who follows you, you separately choose which aggregate statistics (for example a total count or an average rating) and, if you wish, your map. Only people you have accepted see what you chose for them. No first name, rating, photo or encounter detail is ever shared."
                ))
                PrivacyPolicyText(L10n.text(
                    "Carte partagée : si vous la partagez avec une personne, elle voit l’ensemble de votre carte, avec la position exacte de chaque lieu, le type de rencontre, le mois et la ville. Ces informations sont envoyées à nos serveurs sans chiffrement de bout en bout (contrairement à votre journal), afin que la personne puisse les consulter. Elles sont supprimées dès que vous arrêtez de partager votre carte avec tout le monde, ou en cas de désabonnement, de blocage ou de suppression de compte.",
                    "Shared map: if you share it with someone, they see your whole map, with the exact position of each place, the type of encounter, the month and the city. This information is sent to our servers without end-to-end encryption (unlike your journal) so that the person can view it. It is deleted as soon as you stop sharing your map with everyone, or if you are unfollowed, blocked or delete your account."
                ))
                PrivacyPolicyText(L10n.text(
                    "Vous pouvez refuser une demande, retirer un abonné, arrêter de partager une statistique ou votre carte, ou supprimer votre compte à tout moment.",
                    "You can decline a request, remove a follower, stop sharing a statistic or your map, or delete your account at any time."
                ))
            }

            Section(L10n.text("5. Stockage local des données", "5. Local data storage")) {
                PrivacyPolicyText(L10n.text(
                    "Les rencontres, personnes, notes, photos privées, statistiques et positions enregistrées dans BodyX sont conservées sur votre appareil, dans un stockage chiffré protégé par le verrouillage de l’appareil.",
                    "Encounters, people, ratings, private photos, statistics and locations saved in BodyX are kept on your device, in encrypted storage protected by the device lock."
                ))
            }

            Section(L10n.text("6. Exportation de données", "6. Data export")) {
                PrivacyPolicyText(L10n.text(
                    "BodyX permet aux utilisateurs d’exporter certaines informations sous forme de document de sauvegarde.",
                    "BodyX allows users to export certain information as a backup document."
                ))
                PrivacyPolicyText(L10n.text(
                    "Une fois exporté hors de l’application, ce document devient sous la responsabilité exclusive de l’utilisateur.",
                    "Once exported outside the app, this document becomes the sole responsibility of the user."
                ))
                PrivacyPolicyText(L10n.text(
                    "BodyX ne contrôle pas l’utilisation, le stockage ou le partage des fichiers exportés.",
                    "BodyX does not control the use, storage, or sharing of exported files."
                ))
                PrivacyPolicyText(L10n.text(
                    "Nous recommandons aux utilisateurs de protéger ces fichiers et de les partager uniquement avec des personnes de confiance.",
                    "We recommend that users protect these files and share them only with trusted people."
                ))
            }

            Section(L10n.text("7. Accès aux fonctionnalités de l’appareil", "7. Access to device features")) {
                PrivacyPolicyText(L10n.text(
                    "Selon les fonctionnalités utilisées, BodyX peut demander les autorisations suivantes :",
                    "Depending on the features used, BodyX may request the following permissions:"
                ))
                PrivacyPolicyText(L10n.text(
                    "Appareil photo : permet d’ajouter des photos à vos entrées.",
                    "Camera: lets you add photos to your entries."
                ))
                PrivacyPolicyText(L10n.text(
                    "Bibliothèque de photos : permet de sélectionner des photos déjà présentes sur votre appareil.",
                    "Photo library: lets you select photos already stored on your device."
                ))
                PrivacyPolicyText(L10n.text(
                    "Notifications : vous préviennent d’une demande d’abonnement ou de son acceptation, sans afficher de nom.",
                    "Notifications: let you know about a follow request or its acceptance, without showing any name."
                ))
                PrivacyPolicyText(L10n.text(
                    "Recherche de lieux : lorsque vous saisissez une adresse ou une ville, le texte saisi est envoyé au service Plans d’Apple pour proposer des résultats.",
                    "Place search: when you enter an address or city, the text you type is sent to Apple Maps to suggest results."
                ))
                PrivacyPolicyText(L10n.text(
                    "Face ID / Touch ID : permet de sécuriser l’accès à l’application et de protéger vos données contre les accès non autorisés.",
                    "Face ID / Touch ID: helps secure access to the app and protect your data from unauthorized access."
                ))
                PrivacyPolicyText(L10n.text(
                    "Ces autorisations sont facultatives et peuvent être désactivées à tout moment depuis les réglages de votre appareil.",
                    "These permissions are optional and can be disabled at any time from your device settings."
                ))
            }

            Section(L10n.text("8. Sécurité", "8. Security")) {
                PrivacyPolicyText(L10n.text(
                    "La protection de votre vie privée constitue l’une des priorités de BodyX.",
                    "Protecting your privacy is one of BodyX’s priorities."
                ))
                PrivacyPolicyText(L10n.text(
                    "Le journal est chiffré sur l’appareil. S’il est synchronisé, il n’est envoyé que sous forme chiffrée, avec une clé que nous ne détenons pas.",
                    "The journal is encrypted on your device. If synced, it is only sent in encrypted form, with a key we do not hold."
                ))
                PrivacyPolicyText(L10n.text(
                    "BodyX permet de protéger l’accès à vos informations grâce à un code PIN personnel défini par l’utilisateur ainsi qu’aux mécanismes biométriques pris en charge par votre appareil, tels que Face ID ou Touch ID.",
                    "BodyX can protect access to your information with a personal PIN code defined by the user and with biometric mechanisms supported by your device, such as Face ID or Touch ID."
                ))
                PrivacyPolicyText(L10n.text(
                    "Toutefois, la sécurité de vos données dépend également de la protection de votre appareil. Nous vous recommandons d’utiliser un code de verrouillage sécurisé et de maintenir votre système d’exploitation à jour.",
                    "However, the security of your data also depends on the protection of your device. We recommend using a secure device passcode and keeping your operating system up to date."
                ))
            }

            Section(L10n.text("9. Publicité", "9. Advertising")) {
                PrivacyPolicyText(L10n.text(
                    "À ce jour, BodyX n’affiche aucune publicité.",
                    "At this time, BodyX does not display any advertising."
                ))
                PrivacyPolicyText(L10n.text(
                    "Si des services publicitaires sont intégrés dans une future version de l’application, cette politique sera mise à jour afin d’expliquer clairement quelles données pourraient être utilisées et dans quel objectif.",
                    "If advertising services are added in a future version of the app, this policy will be updated to clearly explain what data could be used and for what purpose."
                ))
            }

            Section(L10n.text("10. Protection des mineurs", "10. Protection of minors")) {
                PrivacyPolicyText(L10n.text(
                    "BodyX est destiné aux personnes âgées d’au moins 16 ans.",
                    "BodyX is intended for people who are at least 16 years old."
                ))
                PrivacyPolicyText(L10n.text(
                    "Nous ne collectons pas sciemment de données concernant des enfants de moins de 16 ans.",
                    "We do not knowingly collect data concerning children under 16."
                ))
                PrivacyPolicyText(L10n.text(
                    "Si vous pensez qu’un mineur de moins de 16 ans utilise l’application contrairement à cette politique, veuillez nous contacter.",
                    "If you believe that a minor under 16 is using the app contrary to this policy, please contact us."
                ))
            }

            Section(L10n.text("11. Vos droits", "11. Your rights")) {
                PrivacyPolicyText(L10n.text(
                    "Conformément aux lois applicables en matière de protection des données, vous disposez notamment des droits suivants :",
                    "Under applicable data protection laws, you may have the following rights:"
                ))
                PrivacyPolicyText(L10n.text("Droit d’accès à vos données ;", "Right of access to your data;"))
                PrivacyPolicyText(L10n.text("Droit de rectification ;", "Right to rectification;"))
                PrivacyPolicyText(L10n.text("Droit à l’effacement ;", "Right to erasure;"))
                PrivacyPolicyText(L10n.text("Droit à la limitation du traitement ;", "Right to restriction of processing;"))
                PrivacyPolicyText(L10n.text("Droit d’opposition ;", "Right to object;"))
                PrivacyPolicyText(L10n.text("Droit à la portabilité.", "Right to portability."))
                PrivacyPolicyText(L10n.text(
                    "Votre journal est stocké sur votre appareil et, si vous synchronisez, sous forme chiffrée que nous ne pouvons pas lire. La plupart de ces droits peuvent être exercés directement dans l’application : export de vos données, modification, suppression d’une entrée, suppression de votre compte. Pour toute autre demande, contactez-nous.",
                    "Your journal is stored on your device and, if you sync, in encrypted form that we cannot read. Most of these rights can be exercised directly in the app: exporting your data, editing, deleting an entry, deleting your account. For any other request, contact us."
                ))
            }

            Section(L10n.text("12. Modifications de cette politique", "12. Changes to this policy")) {
                PrivacyPolicyText(L10n.text(
                    "Nous pouvons modifier cette politique de confidentialité afin de refléter l’évolution de l’application ou des exigences légales.",
                    "We may update this privacy policy to reflect changes to the app or legal requirements."
                ))
                PrivacyPolicyText(L10n.text(
                    "La date de dernière mise à jour figurera toujours en haut de cette page.",
                    "The last updated date will always appear at the top of this page."
                ))
            }

            Section(L10n.text("13. Nous contacter", "13. Contact us")) {
                PrivacyPolicyText(L10n.text(
                    "Pour toute question concernant cette politique de confidentialité ou l’application BodyX, vous pouvez nous contacter :",
                    "For any question about this privacy policy or the BodyX app, you can contact us:"
                ))
                PrivacyPolicyText(L10n.text("Email : bodyxapp@gmail.com", "Email: bodyxapp@gmail.com"))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.text("Confidentialité", "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PrivacyPolicyText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    /// `true` seulement si l'utilisateur a réellement terminé une action (enregistrer, envoyer…).
    var onCompletion: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: nil
        )
        // L'export est en clair : on le supprime dès que le partage est terminé ou annulé.
        let urls = activityItems.compactMap { $0 as? URL }
        let onCompletion = onCompletion
        controller.completionWithItemsHandler = { _, completed, _, _ in
            urls.forEach { try? FileManager.default.removeItem(at: $0) }
            onCompletion?(completed)
        }
        return controller
    }

    /// Supprime d'éventuels exports restés dans le dossier temporaire (app fermée pendant le partage).
    static func purgeStaleExports() {
        let dir = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("BodyX-Backup-") || file.lastPathComponent.hasPrefix("BodyX-Note-") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
