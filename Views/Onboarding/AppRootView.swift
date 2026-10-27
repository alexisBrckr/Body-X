import SwiftUI

struct AppRootView: View {
    @EnvironmentObject private var encounterViewModel: EncounterViewModel
    @Environment(AuthenticationViewModel.self) private var authentication
    @AppStorage(OnboardingPolicy.completionKey) private var onboardingCompleted = false

    var body: some View {
        Group {
            switch destination {
            case .evaluating:
                ZStack {
                    Color.themeBlack.ignoresSafeArea()
                    ProgressView()
                        .tint(.themeAccent)
                        .accessibilityLabel(L10n.text("Chargement", "Loading"))
                }
            case .welcome:
                WelcomeView {
                    onboardingCompleted = true
                }
            case .application:
                ContentView()
            }
        }
        .onChange(of: authentication.account?.uid) { _, uid in
            if uid != nil {
                onboardingCompleted = true
            }
        }
    }

    private var destination: OnboardingDestination {
#if DEBUG
        if ProcessInfo.processInfo.environment["BODYX_UI_TEST_FORCE_ONBOARDING"] == "1",
           !authentication.isSignedIn {
            return .welcome
        }
#endif
        if case .loading = authentication.sessionState {
            return .evaluating
        }

        return OnboardingPolicy.destination(
            completed: onboardingCompleted,
            loadingState: encounterViewModel.loadingState,
            hasAuthenticatedSession: authentication.isSignedIn
        )
    }
}

private struct WelcomeView: View {
    @Environment(AuthenticationViewModel.self) private var authentication
    let continueToApplication: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [
                        Color.themeBlack,
                        Color.themeAccent.opacity(0.16),
                        Color.themeBlack
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 28) {
                        Spacer(minLength: 48)

                        WelcomeHeader()

                        VStack(spacing: 14) {
                            NavigationLink {
                                SignUpView()
                            } label: {
                                WelcomeActionLabel(
                                    title: L10n.text("Créer un compte", "Create an account"),
                                    systemImage: "person.crop.circle.badge.plus",
                                    isPrimary: true
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("onboarding.createAccount")

                            NavigationLink {
                                SignInView()
                            } label: {
                                WelcomeActionLabel(
                                    title: L10n.text("Se connecter", "Sign in"),
                                    systemImage: "person.crop.circle.badge.checkmark",
                                    isPrimary: false
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("onboarding.signIn")

                            Button(action: continueToApplication) {
                                WelcomeActionLabel(
                                    title: L10n.text("Continuer sans compte", "Continue without an account"),
                                    systemImage: "lock.shield",
                                    isPrimary: false
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("onboarding.continueWithoutAccount")
                        }

                        Text(L10n.text(
                            "Le compte reste facultatif. Sans compte, le journal complet demeure disponible localement et chiffré.",
                            "An account remains optional. Without an account, the complete journal stays available locally and encrypted."
                        ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

private struct WelcomeHeader: View {
    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.themeAccent.opacity(0.18))
                    .frame(width: 112, height: 112)

                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(Color.themeAccent)
            }

            Text("Body X")
                .font(.system(size: 42, weight: .bold, design: .rounded))

            Text(L10n.text(
                "Ton journal intime, privé par défaut. Crée un compte uniquement si tu souhaites utiliser les fonctions sociales.",
                "Your intimate journal, private by default. Create an account only if you want to use social features."
            ))
            .font(.title3)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
    }
}

private struct WelcomeActionLabel: View {
    let title: String
    let systemImage: String
    let isPrimary: Bool

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .background(isPrimary ? Color.themeAccent : Color.themeSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if !isPrimary {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.themeAccent.opacity(0.35), lineWidth: 1)
                }
            }
    }
}
