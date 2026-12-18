import Foundation

/// Lit l'URL et la clé publique depuis Info.plist (alimentées par `Config/Supabase.xcconfig`).
/// Si la configuration est absente, l'app reste 100 % locale : aucun compte n'est proposé.
nonisolated struct SupabaseConfig: Equatable {
    let url: URL
    let publishableKey: String

    init(url: URL, publishableKey: String) {
        self.url = url
        self.publishableKey = publishableKey
    }

    init?(bundle: Bundle = .main) {
        guard let rawURL = bundle.object(forInfoDictionaryKey: "SupabaseURL") as? String,
              let key = bundle.object(forInfoDictionaryKey: "SupabasePublishableKey") as? String,
              let url = URL(string: rawURL), url.scheme == "https",
              !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        self.init(url: url, publishableKey: key)
    }
}
