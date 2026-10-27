import SwiftUI

struct StatisticsPrivacyView: View {
    @Environment(SharedStatisticsViewModel.self) private var sharedStatistics
    @State private var sensitiveKindToEnable: SharedStatisticKind?

    var body: some View {
        List {
            Section {
                Label(
                    L10n.text("Tout est masqué par défaut", "Everything is hidden by default"),
                    systemImage: "lock.shield.fill"
                )
                .foregroundStyle(Color.themeAccent)

                Text(L10n.text(
                    "Body X calcule ces agrégats sur l’appareil. Seules les valeurs activées sont envoyées ; aucune rencontre source n’est transmise.",
                    "Body X calculates these aggregates on device. Only enabled values are sent; no source encounter is transmitted."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Section(L10n.text("Statistiques visibles par mes abonnés", "Statistics visible to my followers")) {
                ForEach(SharedStatisticKind.allCases) { kind in
                    Toggle(kind.title, isOn: binding(for: kind))
                        .tint(.themeAccent)
                        .disabled(sharedStatistics.isPublishing)
                }
            }

            Section {
                Button {
                    Task { await sharedStatistics.publishNow() }
                } label: {
                    if sharedStatistics.isPublishing {
                        HStack {
                            ProgressView()
                            Text(L10n.text("Publication…", "Publishing…"))
                        }
                    } else {
                        Label(
                            L10n.text("Republier maintenant", "Republish now"),
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                }
                .disabled(sharedStatistics.isPublishing)

                if let date = sharedStatistics.lastPublishedAt {
                    LabeledContent(
                        L10n.text("Dernière publication", "Last published"),
                        value: date.formatted(date: .abbreviated, time: .shortened)
                    )
                    .font(.footnote)
                }
            }

            if let error = sharedStatistics.errorMessage {
                Section {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Text(L10n.text(
                    "La ville et l’activité quotidienne peuvent révéler des habitudes. Active-les seulement si tu acceptes ce risque. Une révocation empêche les futures lectures mais pas les captures déjà faites.",
                    "City and daily activity can reveal habits. Enable them only if you accept that risk. Revocation prevents future reads but not screenshots already taken."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L10n.text("Confidentialité", "Privacy"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            L10n.text("Information sensible", "Sensitive information"),
            isPresented: sensitiveAlertBinding
        ) {
            Button(L10n.text("Activer", "Enable")) {
                guard let kind = sensitiveKindToEnable else { return }
                sensitiveKindToEnable = nil
                Task { await sharedStatistics.set(kind, enabled: true) }
            }
            Button(L10n.text("Annuler", "Cancel"), role: .cancel) {
                sensitiveKindToEnable = nil
            }
        } message: {
            Text(L10n.text(
                "Cette statistique peut révéler des habitudes personnelles à tes abonnés acceptés.",
                "This statistic may reveal personal habits to your accepted followers."
            ))
        }
    }

    private func binding(for kind: SharedStatisticKind) -> Binding<Bool> {
        Binding(
            get: { sharedStatistics.settings.isEnabled(kind) },
            set: { enabled in
                if enabled && kind.isEspeciallySensitive {
                    sensitiveKindToEnable = kind
                } else {
                    Task {
                        await sharedStatistics.set(kind, enabled: enabled)
                    }
                }
            }
        )
    }

    private var sensitiveAlertBinding: Binding<Bool> {
        Binding(
            get: { sensitiveKindToEnable != nil },
            set: { presented in
                if !presented {
                    sensitiveKindToEnable = nil
                }
            }
        )
    }
}
