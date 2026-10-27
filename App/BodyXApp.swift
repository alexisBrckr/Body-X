import SwiftUI
import UIKit
import FirebaseCore
import FirebaseFirestore

#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

#if canImport(FirebaseAppCheck)
private final class BodyXAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        return DeviceCheckProvider(app: app)
    }
}
#endif

final class FirebaseAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
#if canImport(FirebaseAppCheck)
#if DEBUG
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
#else
        AppCheck.setAppCheckProviderFactory(BodyXAppCheckProviderFactory())
#endif
#endif
        FirebaseApp.configure()
        FirebaseRuntimeConfiguration.configureEmulators()

        let firestore = Firestore.firestore()
        let firestoreSettings = firestore.settings
        firestoreSettings.cacheSettings = MemoryCacheSettings(
            garbageCollectorSettings: MemoryLRUGCSettings()
        )
        firestore.settings = firestoreSettings
        return true
    }

#if canImport(GoogleSignIn)
    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }
#endif
}

@main
struct BodyXApp: App {
    @UIApplicationDelegateAdaptor(FirebaseAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm = EncounterViewModel()
    @State private var authentication = AuthenticationViewModel()
    @State private var synchronization: SynchronizationViewModel
    @State private var socialProfile = SocialProfileViewModel()
    @State private var follows = FollowViewModel()
    @State private var sharedStatistics: SharedStatisticsViewModel
    @AppStorage("settings.theme") private var theme: String = "sombre"

    init() {
        let encounterViewModel = EncounterViewModel()
        _vm = State(initialValue: encounterViewModel)
        _synchronization = State(
            initialValue: SynchronizationViewModel(encounterViewModel: encounterViewModel)
        )
        _sharedStatistics = State(
            initialValue: SharedStatisticsViewModel(encounterViewModel: encounterViewModel)
        )
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(vm)
                .environment(authentication)
                .environment(synchronization)
                .environment(socialProfile)
                .environment(follows)
                .environment(sharedStatistics)
                .preferredColorScheme(theme == "light" ? .light : .dark)
                .task {
                    authentication.start()
                }
                .task(id: authentication.account?.uid) {
                    await synchronization.accountChanged(to: authentication.account?.uid)
                    await socialProfile.accountChanged(to: authentication.account)
                    await follows.accountChanged(to: authentication.account?.uid)
                    await sharedStatistics.accountChanged(to: authentication.account?.uid)
                }
                .task(id: vm.dataRevision) {
                    sharedStatistics.localDataChanged()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active || phase == .background else { return }
                    Task {
                        await synchronization.synchronizeNow()
                    }
                }
        }
    }
}
