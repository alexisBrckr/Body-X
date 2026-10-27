import SwiftUI

#if canImport(GoogleSignInSwift)
import GoogleSignInSwift
#endif

struct GoogleAuthenticationButton: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
#if canImport(GoogleSignIn) && canImport(GoogleSignInSwift)
        ZStack {
            GoogleSignInButton(action: action)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .disabled(isLoading)
                .opacity(isLoading ? 0.55 : 1)

            if isLoading {
                ProgressView()
                    .tint(.secondary)
                    .allowsHitTesting(false)
            }
        }
#else
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                HStack {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                    Text(L10n.text("Continuer avec Google", "Continue with Google"))
                        .fontWeight(.semibold)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(true)

            Text(L10n.text(
                "Les produits GoogleSignIn et GoogleSignInSwift doivent être liés à la cible Body X.",
                "The GoogleSignIn and GoogleSignInSwift products must be linked to the Body X target."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
#endif
    }
}
