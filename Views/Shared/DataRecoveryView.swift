import SwiftUI

struct DataRecoveryView: View {
    let state: DataLoadingState
    let message: String
    let retry: () -> Void
    let restorePreviousBackup: () -> Void

    @State private var showRestoreConfirmation = false

    var body: some View {
        ZStack {
            Color.themeBlack.ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.themeAccent)

                VStack(spacing: 8) {
                    Text(title)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(message)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 12) {
                    Button(action: retry) {
                        Label(L10n.text("Réessayer", "Try again"), systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.themeAccent)

                    Button {
                        showRestoreConfirmation = true
                    } label: {
                        Label(
                            L10n.text("Restaurer la copie précédente", "Restore previous copy"),
                            systemImage: "clock.arrow.circlepath"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Text(L10n.text(
                    "Body X n’efface jamais automatiquement le fichier en erreur. Une sauvegarde externe reste nécessaire, notamment avant une désinstallation.",
                    "Body X never automatically deletes the file in error. An external backup is still required, especially before uninstalling."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .padding(28)
            .frame(maxWidth: 520)
        }
        .alert(
            L10n.text("Restaurer la copie précédente ?", "Restore the previous copy?"),
            isPresented: $showRestoreConfirmation
        ) {
            Button(L10n.text("Restaurer", "Restore"), role: .destructive) {
                restorePreviousBackup()
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Le fichier actuel sera conservé dans une copie de récupération avant la tentative.",
                "The current file will be kept in a recovery copy before the attempt."
            ))
        }
    }

    private var title: String {
        switch state {
        case .missingEncryptionKey:
            return L10n.text("Clé locale absente", "Local key missing")
        case .decryptionError:
            return L10n.text("Déchiffrement impossible", "Unable to decrypt")
        case .decodingError:
            return L10n.text("Données illisibles", "Unreadable data")
        case .incompatibleFutureVersion:
            return L10n.text("Version non compatible", "Unsupported version")
        default:
            return L10n.text("Récupération nécessaire", "Recovery required")
        }
    }
}
