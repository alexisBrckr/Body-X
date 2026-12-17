import SwiftUI

/// Section « Compte » des Réglages. Le compte est optionnel : sans lui, tout fonctionne en local.
struct AccountSectionView: View {
    @EnvironmentObject private var session: SessionCoordinator
    @State private var showAuthSheet = false
    @State private var showSignOutConfirmation = false
    @State private var signOutError = false
    @State private var showDeleteConfirmation = false
    @State private var deleteError = false
    @EnvironmentObject private var sync: SyncCoordinator
    @State private var showRecoveryEntry = false
    @State private var recoveryInput = ""

    var body: some View {
        if session.isAvailable {
            Group {
                switch session.state {
                case .unknown:
                    EmptyView()
                case .signedOut:
                    signedOutSection
                case .pendingLink(let account), .signedIn(let account):
                    signedInSection(account)
                }
            }
        }
    }

    private var signedOutSection: some View {
        Section {
            Button {
                showAuthSheet = true
            } label: {
                Label(L10n.text("Se connecter ou créer un compte", "Sign in or create an account"),
                      systemImage: "person.crop.circle")
            }
            .sheet(isPresented: $showAuthSheet) { AccountAuthSheet() }
        } header: {
            Text(L10n.text("Compte (optionnel)", "Account (optional)"))
        } footer: {
            Text(L10n.text(
                "Body X fonctionne sans compte. Tes rencontres restent chiffrées sur cet appareil et ne sont jamais envoyées au compte.",
                "Body X works without an account. Your encounters stay encrypted on this device and are never sent to the account."))
        }
    }

    private func signedInSection(_ account: AccountInfo) -> some View {
        let isPending: Bool = { if case .pendingLink = session.state { return true } else { return false } }()
        return Section {
            HStack(spacing: 12) {
                Image(systemName: account.providers.contains("apple") ? "apple.logo" : (account.providers.contains("google") ? "globe" : "envelope.fill"))
                    .foregroundColor(.themeAccent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.email ?? L10n.text("Compte Apple", "Apple account"))
                        .lineLimit(1)
                    if !account.isEmailVerified {
                        Text(L10n.text("E-mail non confirmé", "Email not confirmed"))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .sheet(isPresented: $showAuthSheet) { AccountAuthSheet() }
            if isPending {
                Button {
                    showAuthSheet = true
                } label: {
                    Label(L10n.text("Rattacher ce journal au compte", "Link this journal to the account"),
                          systemImage: "link")
                }
            }
            if !isPending { syncRows }
            Button(role: .destructive) {
                showSignOutConfirmation = true
            } label: {
                Text(L10n.text("Se déconnecter", "Sign out"))
            }
            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                Text(L10n.text("Supprimer mon compte", "Delete my account"))
            }
        } header: {
            Text(L10n.text("Compte", "Account"))
        } footer: {
            Text(L10n.text("Se déconnecter ne supprime pas ton journal : il reste sur cet appareil.",
                           "Signing out does not delete your journal: it stays on this device."))
        }
        .confirmationDialog(L10n.text("Se déconnecter ?", "Sign out?"),
                            isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
            Button(L10n.text("Se déconnecter", "Sign out"), role: .destructive) {
                Task {
                    do { try await session.signOut() } catch { signOutError = true }
                }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text("Ton journal reste sur cet appareil.", "Your journal stays on this device."))
        }
        .alert(L10n.text("Déconnexion impossible", "Could not sign out"), isPresented: $signOutError) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(L10n.text("Supprimer ton compte ?", "Delete your account?"),
                            isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button(L10n.text("Supprimer définitivement", "Delete permanently"), role: .destructive) {
                Task {
                    let uid = account.uid
                    do {
                        try await session.deleteAccount()
                        sync.forget(uid: uid)
                    } catch { deleteError = true }
                }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "Ton compte, tes abonnements, ton profil et les données synchronisées seront supprimés du serveur. Le journal reste sur cet appareil. Cette action est irréversible.",
                "Your account, follows, profile and synced data will be deleted from the server. The journal stays on this device. This cannot be undone."))
        }
        .alert(L10n.text("Suppression impossible", "Could not delete account"), isPresented: $deleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(L10n.text("Vérifie ta connexion et réessaie.", "Check your connection and try again."))
        }
    }
}

extension AccountSectionView {
    @ViewBuilder fileprivate var syncRows: some View {
        switch sync.status {
        case .unavailable:
            EmptyView()
        case .checking:
            HStack { ProgressView(); Text(L10n.text("Vérification…", "Checking…")).foregroundColor(.secondary) }
        case .needsSetup:
            Button {
                Task { await sync.enable() }
            } label: {
                Label(L10n.text("Activer la synchronisation chiffrée", "Turn on encrypted sync"),
                      systemImage: "lock.icloud")
            }
        case .needsRecoveryCode:
            Button {
                showRecoveryEntry = true
            } label: {
                Label(L10n.text("Entrer mon code de récupération", "Enter my recovery code"),
                      systemImage: "key")
            }
            .sheet(isPresented: $showRecoveryEntry) { recoveryEntrySheet }
        case .deletionBlocked(let count, let fromServer):
            VStack(alignment: .leading, spacing: 10) {
                Label(L10n.text("Synchronisation en pause", "Sync paused"), systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundColor(.orange)
                Text(fromServer
                     ? L10n.text("Un autre appareil veut supprimer \(count) éléments de ce journal. Par sécurité, rien n'a été supprimé.",
                                 "Another device wants to delete \(count) items from this journal. For safety, nothing was deleted.")
                     : L10n.text("Ce journal a perdu \(count) éléments depuis la dernière synchro. Par sécurité, rien n'a été supprimé sur les autres appareils.",
                                 "This journal lost \(count) items since the last sync. For safety, nothing was deleted on your other devices."))
                    .font(.footnote).foregroundColor(.secondary)
                Button(fromServer ? L10n.text("Garder mes données", "Keep my data")
                                  : L10n.text("Restaurer depuis mes autres appareils", "Restore from my other devices")) {
                    Task { await sync.resolveBlockedDeletion(fromServer ? .keepMine : .restoreServer) }
                }
                .buttonStyle(.borderedProminent).tint(.themeAccent)
                Button(L10n.text("Supprimer vraiment", "Really delete"), role: .destructive) {
                    Task { await sync.resolveBlockedDeletion(.allow) }
                }
            }
            .padding(.vertical, 4)
        case .ready, .syncing:
            HStack {
                Label(L10n.text("Synchronisation chiffrée", "Encrypted sync"), systemImage: "checkmark.icloud")
                Spacer()
                if sync.status == .syncing { ProgressView() }
                else if let last = sync.lastSync {
                    Text(last, style: .time).font(.footnote).foregroundColor(.secondary)
                }
            }
            Button {
                Task { await sync.syncNow() }
            } label: {
                Text(L10n.text("Synchroniser maintenant", "Sync now"))
            }
            .disabled(sync.status == .syncing)
        }
        if let failure = sync.failure {
            Text(failureMessage(failure)).font(.footnote).foregroundColor(.red)
        }
        if let code = sync.recoveryCodeToShow {
            recoveryCodeCard(code)
        }
    }

    fileprivate func failureMessage(_ failure: SyncCoordinator.Failure) -> String {
        switch failure {
        case .network: return L10n.text("Connexion impossible. Réessaie plus tard.", "Could not connect. Try again later.")
        case .invalidCode: return L10n.text("Code incorrect.", "Incorrect code.")
        case .keyExists: return L10n.text("La synchronisation est déjà activée sur un autre appareil : entre ton code de récupération.",
                                          "Sync is already on for another device: enter your recovery code.")
        case .other: return L10n.text("La synchronisation a échoué.", "Sync failed.")
        }
    }

    fileprivate func recoveryCodeCard(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("Ton code de secours", "Your backup code")).font(.headline)
            Text(code).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Text(L10n.text(
                "Tes appareils partagent la clé via le Trousseau iCloud : tu n'as rien à saisir. Ce code ne sert que si le Trousseau iCloud est désactivé. Note-le en lieu sûr : il est affiché une seule fois et personne ne peut le retrouver.",
                "Your devices share the key through iCloud Keychain: nothing to type. This code is only needed if iCloud Keychain is off. Keep it safe: it is shown once and nobody can recover it."))
                .font(.footnote).foregroundColor(.secondary)
            Button(L10n.text("J'ai noté mon code", "I saved my code")) { sync.recoveryCodeToShow = nil }
                .buttonStyle(.borderedProminent).tint(.themeAccent)
        }
        .padding(.vertical, 4)
    }

    fileprivate var recoveryEntrySheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("XXXX-XXXX-XXXX-…", text: $recoveryInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                } footer: {
                    Text(L10n.text("Le code affiché lors de l'activation de la synchronisation, sur ton premier appareil.",
                                   "The code shown when you turned on sync on your first device."))
                }
                if sync.failure == .invalidCode {
                    Text(failureMessage(.invalidCode)).foregroundColor(.red).font(.footnote)
                }
                Button(L10n.text("Déverrouiller", "Unlock")) {
                    Task {
                        await sync.restore(code: recoveryInput)
                        if sync.status != .needsRecoveryCode { showRecoveryEntry = false; recoveryInput = "" }
                    }
                }
                .disabled(recoveryInput.count < 8)
            }
            .navigationTitle(L10n.text("Code de récupération", "Recovery code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("Fermer", "Close")) { showRecoveryEntry = false }
                }
            }
        }
    }
}

/// Demande de rattachement du journal de l'appareil au compte qui vient de se connecter.
struct LinkJournalContent: View {
    @EnvironmentObject private var session: SessionCoordinator
    @Environment(\.dismiss) private var dismiss
    let account: AccountInfo
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "link.circle.fill")
                    .font(.system(size: 56))
                    .foregroundColor(.themeAccent)
                Text(L10n.text("Rattacher ce journal à ton compte ?", "Link this journal to your account?"))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(L10n.text(
                    "Le journal de cet appareil sera associé à ce compte. Il restera chiffré ici, et un autre compte ne pourra pas s'y connecter sur cet appareil.",
                    "This device's journal will be linked to this account. It stays encrypted here, and another account will not be able to sign in on this device."))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
                Button {
                    do { try session.confirmLink() } catch { failed = true }
                } label: {
                    Text(L10n.text("Rattacher", "Link"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.themeAccent)

                Button(L10n.text("Annuler", "Cancel")) {
                    Task {
                        await session.cancelLink()
                        dismiss()
                    }
                }
            }
            .padding(24)
            .alert(L10n.text("Rattachement impossible", "Could not link"), isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
