import SwiftUI

extension ReportReason {
    var label: String {
        switch self {
        case .inappropriate: return L10n.text("Contenu inapproprié", "Inappropriate content")
        case .harassment: return L10n.text("Harcèlement", "Harassment")
        case .impersonation: return L10n.text("Usurpation d'identité", "Impersonation")
        case .other: return L10n.text("Autre", "Other")
        }
    }
}

/// Personne en cours de signalement ou de blocage (un seul état partagé par les menus d'un écran).
struct ModerationState {
    var reportTarget: SocialProfile?
    var blockTarget: SocialProfile?
    var reportSent = false
}

/// Les deux actions « Signaler » et « Bloquer », à placer dans un `Menu`.
struct ModerationButtons: View {
    let profile: SocialProfile
    @Binding var state: ModerationState

    var body: some View {
        Button { state.reportTarget = profile } label: {
            Label(L10n.text("Signaler", "Report"), systemImage: "exclamationmark.bubble")
        }
        Button(role: .destructive) { state.blockTarget = profile } label: {
            Label(L10n.text("Bloquer", "Block"), systemImage: "nosign")
        }
    }
}

private struct ModerationDialogs: ViewModifier {
    @EnvironmentObject private var social: SocialCoordinator
    @Binding var state: ModerationState
    let onBlocked: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(L10n.text("Signaler cette personne ?", "Report this person?"),
                                isPresented: Binding(get: { state.reportTarget != nil },
                                                     set: { if !$0 { state.reportTarget = nil } }),
                                titleVisibility: .visible, presenting: state.reportTarget) { target in
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    Button(reason.label) {
                        Task { if await social.report(target, reason: reason) { state.reportSent = true } }
                    }
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            } message: { target in
                Text(target.title)
            }
            .confirmationDialog(L10n.text("Bloquer cette personne ?", "Block this person?"),
                                isPresented: Binding(get: { state.blockTarget != nil },
                                                     set: { if !$0 { state.blockTarget = nil } }),
                                titleVisibility: .visible, presenting: state.blockTarget) { target in
                Button(L10n.text("Bloquer", "Block"), role: .destructive) {
                    Task { await social.block(target); onBlocked() }
                }
                Button(L10n.text("Annuler", "Cancel"), role: .cancel) {}
            } message: { target in
                Text(L10n.text("\(target.title) ne pourra plus te trouver ni te suivre, et ne sera pas prévenu. Tu pourras le débloquer depuis l'onglet Amis.",
                               "\(target.title) won't be able to find or follow you, and won't be notified. You can unblock them from the Friends tab."))
            }
            .alert(L10n.text("Signalement envoyé", "Report sent"), isPresented: $state.reportSent) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(L10n.text("Merci. Tu peux aussi bloquer cette personne pour ne plus la voir.",
                               "Thank you. You can also block this person so you no longer see them."))
            }
    }
}

extension View {
    func moderationDialogs(_ state: Binding<ModerationState>, onBlocked: @escaping () -> Void = {}) -> some View {
        modifier(ModerationDialogs(state: state, onBlocked: onBlocked))
    }
}

/// Liste des personnes bloquées, avec le déblocage.
struct BlockedAccountsView: View {
    @EnvironmentObject private var social: SocialCoordinator

    var body: some View {
        List {
            if social.blocked.isEmpty {
                Text(L10n.text("Aucun compte bloqué.", "No blocked accounts."))
                    .foregroundColor(.secondary)
            }
            ForEach(social.blocked) { profile in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.title).font(.body.weight(.semibold))
                        if !profile.username.isEmpty && !profile.displayName.isEmpty {
                            Text("@" + profile.username).font(.footnote).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Button(L10n.text("Débloquer", "Unblock")) { Task { await social.unblock(profile) } }
                        .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle(L10n.text("Comptes bloqués", "Blocked accounts"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
