import SwiftUI

struct AccountDeletionView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @EnvironmentObject private var encounterViewModel: EncounterViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var deletion = AccountDeletionViewModel()
    @State private var confirmation = ""
    @State private var deleteLocalJournal = false
    @State private var localDeletionError: String?

    let onCompleted: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                AccountDeletionConsequencesSection()
                AccountDeletionLocalChoiceSection(deleteLocalJournal: $deleteLocalJournal)
                AccountDeletionConfirmationSection(confirmation: $confirmation)

                if let errorMessage = deletion.errorMessage ?? localDeletionError {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await deleteAccount()
                        }
                    } label: {
                        HStack {
                            if deletion.isDeleting {
                                ProgressView()
                            }
                            Text(L10n.text("Supprimer définitivement", "Delete permanently"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(confirmation != "SUPPRIMER" || deletion.isDeleting)
                }
            }
            .navigationTitle(L10n.text("Supprimer le compte", "Delete account"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(deletion.isDeleting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Annuler", "Cancel")) {
                        dismiss()
                    }
                    .disabled(deletion.isDeleting)
                }
            }
        }
    }

    private func deleteAccount() async {
        guard let uid = authentication.account?.uid else { return }
        localDeletionError = nil
        guard await deletion.deleteRemoteAccount() else { return }

        if deleteLocalJournal {
            do {
                try encounterViewModel.deleteLocalJournalAfterAccountDeletion()
                try SyncKeyManager().removeKey(for: uid)
            } catch {
                localDeletionError = L10n.text(
                    "Le compte distant est supprimé, mais le journal local n’a pas pu être effacé complètement. Il reste chiffré sur cet appareil.",
                    "The remote account was deleted, but the local journal could not be fully erased. It remains encrypted on this device."
                )
            }
        }

        onCompleted()
    }
}

private struct AccountDeletionConsequencesSection: View {
    var body: some View {
        Section(L10n.text("Conséquences", "Consequences")) {
            Label(
                L10n.text(
                    "Le profil, le pseudonyme, les abonnements, les demandes, les statistiques publiées et les données synchronisées seront supprimés.",
                    "The profile, username, follows, requests, published statistics, and synchronized data will be deleted."
                ),
                systemImage: "person.crop.circle.badge.xmark"
            )
            Label(
                L10n.text(
                    "Cette opération nécessite le backend sécurisé Body X et ne peut pas être annulée.",
                    "This action requires the secure Body X backend and cannot be undone."
                ),
                systemImage: "server.rack"
            )
        }
    }
}

private struct AccountDeletionLocalChoiceSection: View {
    @Binding var deleteLocalJournal: Bool

    var body: some View {
        Section {
            Toggle(
                L10n.text(
                    "Supprimer aussi le journal local de cet appareil",
                    "Also delete the local journal from this device"
                ),
                isOn: $deleteLocalJournal
            )
            .tint(.red)
        } footer: {
            Text(L10n.text(
                "Désactivé par défaut. Si tu le laisses désactivé, les rencontres locales restent chiffrées et intactes.",
                "Off by default. If left off, local encounters remain encrypted and unchanged."
            ))
        }
    }
}

private struct AccountDeletionConfirmationSection: View {
    @Binding var confirmation: String

    var body: some View {
        Section {
            TextField("SUPPRIMER", text: $confirmation)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .privacySensitive()
        } header: {
            Text(L10n.text(
                "Saisis SUPPRIMER pour confirmer",
                "Type SUPPRIMER to confirm"
            ))
        }
    }
}
