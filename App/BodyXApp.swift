import SwiftUI

@main
struct BodyXApp: App {
    @StateObject private var vm: EncounterViewModel
    @StateObject private var session: SessionCoordinator
    @StateObject private var sync: SyncCoordinator
    @StateObject private var social: SocialCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("settings.theme") private var theme: String = "sombre"

    init() {
        ActivityShareSheet.purgeStaleExports()
        let journal = EncounterViewModel()
        let session = SessionCoordinator.makeDefault()
        _vm = StateObject(wrappedValue: journal)
        _session = StateObject(wrappedValue: session)
        _sync = StateObject(wrappedValue: SyncCoordinator.makeDefault(session: session, journal: journal))
        _social = StateObject(wrappedValue: SocialCoordinator.makeDefault(session: session, journal: journal))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(session)
                .environmentObject(sync)
                .environmentObject(social)
                // Synchro dès l'ouverture, puis régulièrement tant que l'app est au premier plan
                // (un échec réseau est donc réessayé tout seul).
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        await sync.syncNow()
                        try? await Task.sleep(nanoseconds: 45_000_000_000)
                    }
                }
                .task { await session.start() }
                .preferredColorScheme(theme == "light" ? .light : .dark)
        }
    }
}
