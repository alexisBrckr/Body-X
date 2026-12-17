import SwiftUI

@main
struct BodyXApp: App {
    @StateObject private var vm = EncounterViewModel()
    @StateObject private var session = SessionCoordinator.makeDefault()
    @AppStorage("settings.theme") private var theme: String = "sombre"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(session)
                .task { await session.start() }
                .preferredColorScheme(theme == "light" ? .light : .dark)
        }
    }
}
