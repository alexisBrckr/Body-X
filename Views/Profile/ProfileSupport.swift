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
                PrivacyPolicyText(L10n.text("Dernière mise à jour : 11 octobre 2026", "Last updated: October 11, 2026"))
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
                    "Les informations que vous saisissez dans BodyX, notamment les noms, surnoms, notes, dates, photos et autres informations personnelles que vous choisissez d’enregistrer, sont stockées exclusivement sur votre appareil.",
                    "The information you enter in BodyX, including names, nicknames, notes, dates, photos, and other personal information you choose to save, is stored exclusively on your device."
                ))
                PrivacyPolicyText(L10n.text(
                    "BodyX ne transmet pas ces informations à nos serveurs.",
                    "BodyX does not send this information to our servers."
                ))
                PrivacyPolicyText(L10n.text(
                    "Nous n’avons aucun accès à vos données personnelles ou à votre contenu.",
                    "We do not have access to your personal data or your content."
                ))
                PrivacyPolicyText(L10n.text(
                    "Nous ne pouvons pas consulter, récupérer, analyser ou partager les informations que vous enregistrez dans l’application.",
                    "We cannot view, retrieve, analyze, or share the information you save in the app."
                ))
            }

            Section(L10n.text("3. Compte Body X facultatif", "3. Optional Body X account")) {
                PrivacyPolicyText(L10n.text(
                    "BodyX peut être utilisé sans créer de compte. Les fonctionnalités principales et le journal local restent accessibles sans connexion.",
                    "BodyX can be used without creating an account. Core features and the local journal remain available without signing in."
                ))
                PrivacyPolicyText(L10n.text(
                    "Si vous choisissez de créer un compte ou de vous connecter avec Google, Firebase Authentication traite votre identifiant de compte, votre adresse e-mail et les informations de profil fournies par le fournisseur de connexion.",
                    "If you choose to create an account or sign in with Google, Firebase Authentication processes your account identifier, email address, and profile information supplied by the sign-in provider."
                ))
                PrivacyPolicyText(L10n.text(
                    "BodyX ne stocke jamais votre mot de passe. La connexion au compte ne remplace pas le code Body X, Face ID ou Touch ID.",
                    "BodyX never stores your password. Account sign-in does not replace the Body X code, Face ID, or Touch ID."
                ))
            }

            Section(L10n.text("4. Stockage local des données", "4. Local data storage")) {
                PrivacyPolicyText(L10n.text(
                    "Les rencontres, personnes, notes, photos privées, statistiques et positions enregistrées dans BodyX sont conservées localement sur votre appareil.",
                    "Encounters, people, notes, private photos, statistics, and locations saved in BodyX are kept locally on your device."
                ))
                PrivacyPolicyText(L10n.text(
                    "Le journal personnel n’est pas synchronisé avec Firebase lors d’une connexion ou d’une déconnexion.",
                    "The personal journal is not synchronized with Firebase when signing in or out."
                ))
                PrivacyPolicyText(L10n.text(
                    "Lorsque vous utilisez un compte, un profil Body X minimal peut être enregistré dans Cloud Firestore : identifiant Firebase, nom d’affichage, avatar public facultatif et date de création. L’adresse e-mail reste gérée par Firebase Authentication et n’est pas ajoutée au profil Firestore.",
                    "When you use an account, a minimal Body X profile may be stored in Cloud Firestore: Firebase identifier, display name, optional public avatar, and creation date. The email address remains managed by Firebase Authentication and is not added to the Firestore profile."
                ))
            }

            Section(L10n.text("5. Exportation de données", "5. Data export")) {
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

            Section(L10n.text("6. Accès aux fonctionnalités de l’appareil", "6. Access to device features")) {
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
                    "Face ID / Touch ID : permet de sécuriser l’accès à l’application et de protéger vos données contre les accès non autorisés.",
                    "Face ID / Touch ID: helps secure access to the app and protect your data from unauthorized access."
                ))
                PrivacyPolicyText(L10n.text(
                    "Ces autorisations sont facultatives et peuvent être désactivées à tout moment depuis les réglages de votre appareil.",
                    "These permissions are optional and can be disabled at any time from your device settings."
                ))
            }

            Section(L10n.text("7. Sécurité", "7. Security")) {
                PrivacyPolicyText(L10n.text(
                    "La protection de votre vie privée constitue l’une des priorités de BodyX.",
                    "Protecting your privacy is one of BodyX’s priorities."
                ))
                PrivacyPolicyText(L10n.text(
                    "Le journal reste chiffré sur l’appareil. Si vous activez volontairement la synchronisation privée, son contenu est chiffré de bout en bout avant tout envoi vers Firebase.",
                    "The journal remains encrypted on device. If you voluntarily enable private synchronization, its content is end-to-end encrypted before anything is sent to Firebase."
                ))
                PrivacyPolicyText(L10n.text(
                    "BodyX permet de protéger l’accès à vos informations grâce à un code PIN personnel défini par l’utilisateur ainsi qu’aux mécanismes biométriques pris en charge par votre appareil, tels que Face ID ou Touch ID.",
                    "BodyX can protect access to your information with a personal PIN code defined by the user and with biometric mechanisms supported by your device, such as Face ID or Touch ID."
                ))
                PrivacyPolicyText(L10n.text(
                    "Le profil social, les demandes d’abonnement, les blocages et les statistiques agrégées explicitement autorisées sont stockés dans Firebase. L’adresse e-mail n’est jamais utilisée pour la recherche.",
                    "The social profile, follow requests, blocks, and explicitly allowed aggregate statistics are stored in Firebase. Email is never used for search."
                ))
                PrivacyPolicyText(L10n.text(
                    "Aucune rencontre source, identité de personne, photo privée, adresse ou note du journal n’est publiée dans l’espace social. Toutes les statistiques sociales sont masquées par défaut.",
                    "No source encounter, person identity, private photo, address, or journal note is published to the social area. All social statistics are hidden by default."
                ))
                PrivacyPolicyText(L10n.text(
                    "Toutefois, la sécurité de vos données dépend également de la protection de votre appareil. Nous vous recommandons d’utiliser un code de verrouillage sécurisé et de maintenir votre système d’exploitation à jour.",
                    "However, the security of your data also depends on the protection of your device. We recommend using a secure device passcode and keeping your operating system up to date."
                ))
            }

            Section(L10n.text("8. Publicité", "8. Advertising")) {
                PrivacyPolicyText(L10n.text(
                    "À ce jour, BodyX n’affiche aucune publicité.",
                    "At this time, BodyX does not display any advertising."
                ))
                PrivacyPolicyText(L10n.text(
                    "Si des services publicitaires sont intégrés dans une future version de l’application, cette politique sera mise à jour afin d’expliquer clairement quelles données pourraient être utilisées et dans quel objectif.",
                    "If advertising services are added in a future version of the app, this policy will be updated to clearly explain what data could be used and for what purpose."
                ))
            }

            Section(L10n.text("9. Protection des mineurs", "9. Protection of minors")) {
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

            Section(L10n.text("10. Vos droits", "10. Your rights")) {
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
                    "Étant donné que les données sont stockées uniquement sur votre appareil et ne sont pas accessibles par BodyX, la plupart de ces droits peuvent être exercés directement par vous depuis l’application ou en supprimant vos données localement.",
                    "Because the data is stored only on your device and is not accessible by BodyX, most of these rights can be exercised directly by you in the app or by deleting your local data."
                ))
            }

            Section(L10n.text("11. Modifications de cette politique", "11. Changes to this policy")) {
                PrivacyPolicyText(L10n.text(
                    "Nous pouvons modifier cette politique de confidentialité afin de refléter l’évolution de l’application ou des exigences légales.",
                    "We may update this privacy policy to reflect changes to the app or legal requirements."
                ))
                PrivacyPolicyText(L10n.text(
                    "La date de dernière mise à jour figurera toujours en haut de cette page.",
                    "The last updated date will always appear at the top of this page."
                ))
            }

            Section(L10n.text("12. Nous contacter", "12. Contact us")) {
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
    let activityItems: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: activityItems.map { $0 as Any },
            applicationActivities: nil
        )
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
