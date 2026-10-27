import SwiftUI

struct SocialProfileEditorView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    @Environment(SocialProfileViewModel.self) private var socialProfile
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var username = ""
    @State private var avatarEmoji = ""
    @State private var avatarColorHex = "#C084FC"
    @State private var didSeedFields = false

    private let colors = ["#C084FC", "#F472B6", "#60A5FA", "#34D399", "#F59E0B", "#F87171"]

    var body: some View {
        Form {
            Section {
                SocialAvatarView(
                    emoji: avatarEmoji,
                    colorHex: avatarColorHex,
                    displayName: displayName,
                    size: 88
                )
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField(L10n.text("Nom affiché", "Display name"), text: $displayName)
                    .textContentType(.name)
                    .onChange(of: displayName) { _, newValue in
                        displayName = InputSanitizer.cleanSingleLine(newValue, maxLength: 60)
                    }
                    .accessibilityIdentifier("social.displayName")

                TextField("@pseudo", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .onChange(of: username) { _, newValue in
                        username = SocialProfileValidation.normalizeUsername(newValue)
                    }
                    .accessibilityIdentifier("social.username")

                UsernameAvailabilityLabel(availability: socialProfile.usernameAvailability)
            } header: {
                Text(L10n.text("Identité sociale", "Social identity"))
            } footer: {
                Text(L10n.text(
                    "3 à 20 caractères : lettres minuscules, chiffres, point et tiret bas. Le pseudo sert uniquement à la recherche Body X.",
                    "3 to 20 characters: lowercase letters, numbers, periods, and underscores. The username is used only for Body X search."
                ))
            }

            Section(L10n.text("Avatar social", "Social avatar")) {
                TextField(L10n.text("Emoji facultatif", "Optional emoji"), text: $avatarEmoji)
                    .onChange(of: avatarEmoji) { _, newValue in
                        avatarEmoji = InputSanitizer.cleanEmoji(newValue)
                    }

                HStack(spacing: 14) {
                    ForEach(colors, id: \.self) { color in
                        Button {
                            avatarColorHex = color
                        } label: {
                            Circle()
                                .fill(Color(hex: color))
                                .frame(width: 32, height: 32)
                                .overlay {
                                    Circle()
                                        .stroke(
                                            avatarColorHex == color ? Color.primary : Color.clear,
                                            lineWidth: 2
                                        )
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color)
                    }
                }

                Text(L10n.text(
                    "L’avatar du journal privé n’est jamais réutilisé automatiquement.",
                    "The private journal avatar is never reused automatically."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            if let error = socialProfile.errorMessage {
                Section {
                    Text(error).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(
            socialProfile.profile == nil
                ? L10n.text("Créer ton profil", "Create your profile")
                : L10n.text("Modifier le profil", "Edit profile")
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.text("Enregistrer", "Save")) {
                    save()
                }
                .disabled(!canSave || socialProfile.isSaving)
                .accessibilityIdentifier("social.save")
            }
        }
        .overlay {
            if socialProfile.isSaving {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .task(id: username) {
            guard didSeedFields else { return }
            await socialProfile.checkUsernameAvailability(username)
        }
        .onAppear {
            seedFields()
        }
    }

    private var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (socialProfile.usernameAvailability == .available ||
         SocialProfileValidation.normalizeUsername(username) == socialProfile.profile?.normalizedUsername)
    }

    private func seedFields() {
        guard !didSeedFields else { return }
        let profile = socialProfile.profile
        displayName = profile?.displayName
            ?? authentication.account?.displayName
            ?? ""
        username = profile?.username ?? ""
        avatarEmoji = profile?.avatarEmoji ?? ""
        avatarColorHex = profile?.avatarColorHex ?? "#C084FC"
        didSeedFields = true
    }

    private func save() {
        Task {
            if await socialProfile.save(
                displayName: displayName,
                username: username,
                avatarEmoji: avatarEmoji,
                avatarColorHex: avatarColorHex
            ) {
                dismiss()
            }
        }
    }
}

struct SocialAvatarView: View {
    let emoji: String
    let colorHex: String
    let displayName: String
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hex: colorHex))
            Text(content)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(displayName)
    }

    private var content: String {
        if !emoji.isEmpty { return emoji }
        let initials = displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
        let value = String(initials).uppercased()
        return value.isEmpty ? "?" : value
    }
}

private struct UsernameAvailabilityLabel: View {
    let availability: UsernameAvailability

    var body: some View {
        switch availability {
        case .unchecked:
            EmptyView()
        case .checking:
            Label(L10n.text("Vérification…", "Checking…"), systemImage: "clock")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .available:
            Label(L10n.text("Pseudonyme disponible", "Username available"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .unavailable:
            Label(L10n.text("Pseudonyme déjà utilisé", "Username already used"), systemImage: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .invalid(let message):
            Label(message, systemImage: "exclamationmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        case .failed:
            Label(L10n.text("Vérification impossible", "Unable to check"), systemImage: "wifi.exclamationmark")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}
