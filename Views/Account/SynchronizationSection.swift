import SwiftUI

struct SynchronizationSection: View {
    @Environment(SynchronizationViewModel.self) private var synchronization

    @State private var showActivationConfirmation = false
    @State private var showRecoveryCode = false
    @State private var showDisableConfirmation = false
    @State private var showAccountTransferConfirmation = false
    @State private var recoveryCode = ""

    var body: some View {
        Section(L10n.text("Synchronisation", "Synchronization")) {
            SyncStatusRow(
                status: synchronization.status,
                lastSuccessfulSync: synchronization.lastSuccessfulSync
            )

            if synchronization.requiresAccountDecision {
                Text(L10n.text(
                    "Ce journal était associé à un autre compte. Body X bloque tout envoi afin d’éviter de mélanger les journaux.",
                    "This journal was associated with another account. Body X blocks uploads to prevent journals from being mixed."
                ))
                .font(.footnote)
                .foregroundStyle(.orange)

                Button {
                    showAccountTransferConfirmation = true
                } label: {
                    Label(
                        L10n.text(
                            "Associer ce journal au compte actuel",
                            "Associate this journal with the current account"
                        ),
                        systemImage: "person.crop.circle.badge.checkmark"
                    )
                }
            } else if synchronization.requiresRecoveryCode {
                RecoveryCodeEntry(code: $recoveryCode)
                Button(L10n.text("Récupérer ce journal", "Recover this journal")) {
                    let submittedCode = recoveryCode
                    Task {
                        await synchronization.recover(with: submittedCode)
                        if !synchronization.requiresRecoveryCode {
                            recoveryCode = ""
                        }
                    }
                }
                .disabled(recoveryCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if synchronization.isEnabled {
                Text(L10n.text(
                    "Les données du journal sont synchronisées. Les photos restent uniquement sur chaque appareil.",
                    "Journal data is synchronized. Photos remain only on each device."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)

                Button {
                    Task {
                        await synchronization.synchronizeNow()
                    }
                } label: {
                    Label(
                        L10n.text("Synchroniser maintenant", "Synchronize now"),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
                .disabled(synchronization.status == .syncing)

                Button(role: .destructive) {
                    showDisableConfirmation = true
                } label: {
                    Label(
                        L10n.text("Désactiver la synchronisation", "Disable synchronization"),
                        systemImage: "icloud.slash"
                    )
                }
            } else {
                Text(L10n.text(
                    "Ton journal reste utilisable hors ligne. Son activation envoie uniquement des données chiffrées de bout en bout et ne partage rien avec tes amis.",
                    "Your journal remains available offline. Enabling this sends only end-to-end encrypted data and shares nothing with friends."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)

                Button {
                    showActivationConfirmation = true
                } label: {
                    Label(
                        L10n.text(
                            "Activer la synchronisation chiffrée",
                            "Enable encrypted synchronization"
                        ),
                        systemImage: "lock.icloud"
                    )
                }
                .disabled(synchronization.status == .syncing)
            }

            if case .error(let message) = synchronization.status {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .confirmationDialog(
            L10n.text(
                "Transférer ce journal local ?",
                "Transfer this local journal?"
            ),
            isPresented: $showAccountTransferConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.text("Associer au compte actuel", "Associate with current account")) {
                synchronization.authorizeLocalJournalForCurrentAccount()
            }
            Button(L10n.text("Conserver isolé", "Keep isolated"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Une sauvegarde locale sera créée. Le journal ne sera envoyé qu’après une seconde confirmation d’activation de la synchronisation.",
                "A local backup will be created. The journal will only be uploaded after a second synchronization activation confirmation."
            ))
        }
        .confirmationDialog(
            L10n.text(
                "Activer la synchronisation chiffrée ?",
                "Enable encrypted synchronization?"
            ),
            isPresented: $showActivationConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.text("Continuer", "Continue")) {
                Task {
                    await synchronization.prepareSynchronization()
                    showRecoveryCode = synchronization.recoveryCodeToDisplay != nil
                }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Une sauvegarde locale sera créée avant le premier transfert. La clé de chiffrement sera protégée et synchronisée par le Trousseau iCloud. Les photos resteront uniquement sur chaque appareil.",
                "A local backup will be created before the first transfer. The encryption key will be protected and synchronized by iCloud Keychain. Photos will remain only on each device."
            ))
        }
        .confirmationDialog(
            L10n.text(
                "Désactiver la synchronisation ?",
                "Disable synchronization?"
            ),
            isPresented: $showDisableConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                L10n.text("Désactiver", "Disable"),
                role: .destructive
            ) {
                synchronization.disableSynchronization()
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Le journal local et les données chiffrées déjà envoyées ne seront pas supprimés.",
                "The local journal and encrypted data already uploaded will not be deleted."
            ))
        }
        .sheet(isPresented: $showRecoveryCode, onDismiss: {
            synchronization.clearDisplayedRecoveryCode()
        }) {
            if let code = synchronization.recoveryCodeToDisplay {
                RecoveryCodeSheet(recoveryCode: code)
            }
        }
    }
}

private struct SyncStatusRow: View {
    let status: SyncStatus
    let lastSuccessfulSync: Date?

    var body: some View {
        LabeledContent {
            HStack(spacing: 7) {
                if status == .syncing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: iconName)
                        .foregroundStyle(iconColor)
                }
                Text(statusText)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Label(
                L10n.text("État", "Status"),
                systemImage: "shield.lefthalf.filled"
            )
        }

        if let lastSuccessfulSync {
            LabeledContent(L10n.text("Dernière réussite", "Last successful sync")) {
                Text(lastSuccessfulSync, format: .dateTime.day().month().year().hour().minute())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusText: String {
        switch status {
        case .disabled:
            L10n.text("Désactivée", "Disabled")
        case .needsRecovery:
            L10n.text("Phrase de récupération requise", "Recovery phrase required")
        case .ready:
            L10n.text("Prête", "Ready")
        case .syncing:
            L10n.text("En cours…", "In progress…")
        case .synchronized:
            L10n.text("Synchronisée", "Synchronized")
        case .offline:
            L10n.text("Hors ligne", "Offline")
        case .error:
            L10n.text("Erreur", "Error")
        }
    }

    private var iconName: String {
        switch status {
        case .synchronized:
            "checkmark.icloud.fill"
        case .needsRecovery:
            "key.fill"
        case .offline:
            "wifi.slash"
        case .error:
            "exclamationmark.icloud.fill"
        case .disabled:
            "icloud.slash"
        case .ready, .syncing:
            "icloud.fill"
        }
    }

    private var iconColor: Color {
        switch status {
        case .synchronized:
            .green
        case .error, .offline:
            .orange
        case .disabled:
            .secondary
        case .needsRecovery, .ready, .syncing:
            .themeAccent
        }
    }
}

private struct RecoveryCodeEntry: View {
    @Binding var code: String

    var body: some View {
        SecureField(
            L10n.text("Phrase de récupération", "Recovery phrase"),
            text: $code
        )
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .privacySensitive()

        Text(L10n.text(
            "La phrase n’est ni enregistrée dans Firebase ni envoyée dans les journaux.",
            "The phrase is neither stored in Firebase nor written to logs."
        ))
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

private struct RecoveryCodeSheet: View {
    @Environment(SynchronizationViewModel.self) private var synchronization
    @Environment(\.dismiss) private var dismiss

    let recoveryCode: String

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "key.horizontal.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Color.themeAccent)

                Text(L10n.text(
                    "Code de secours facultatif",
                    "Optional recovery code"
                ))
                .font(.title2.bold())

                Text(L10n.text(
                    "La clé est synchronisée automatiquement par le Trousseau iCloud entre tes appareils Apple. Tu peux aussi conserver ce code hors de l’app comme solution de secours.",
                    "Your key is synchronized automatically through iCloud Keychain across your Apple devices. You may also keep this code outside the app as a backup."
                ))
                .foregroundStyle(.secondary)

                Text(recoveryCode)
                    .font(.body.monospaced().weight(.semibold))
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .privacySensitive()

                Button {
                    synchronization.clearDisplayedRecoveryCode()
                    dismiss()
                } label: {
                    Text(L10n.text("Continuer", "Continue"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.themeAccent)

                if case .error(let message) = synchronization.status {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Spacer()
            }
            .padding()
            .navigationTitle(L10n.text("Synchronisation", "Synchronization"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
