import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseStorage

enum FirebaseRuntimeConfiguration {
    static var usesEmulators: Bool {
#if DEBUG
        ProcessInfo.processInfo.environment["BODYX_USE_FIREBASE_EMULATORS"] == "1"
#else
        false
#endif
    }

    static var emulatorHost: String {
        ProcessInfo.processInfo.environment["BODYX_FIREBASE_EMULATOR_HOST"] ?? "127.0.0.1"
    }

    static func configureEmulators() {
#if DEBUG
        if ProcessInfo.processInfo.environment["BODYX_UI_TEST_SIGN_OUT"] == "1" {
            try? Auth.auth().signOut()
        }
#endif
        guard usesEmulators else { return }

        Auth.auth().useEmulator(
            withHost: emulatorHost,
            port: emulatorPort(named: "BODYX_AUTH_EMULATOR_PORT", default: 9099)
        )
        Firestore.firestore().useEmulator(
            withHost: emulatorHost,
            port: emulatorPort(named: "BODYX_FIRESTORE_EMULATOR_PORT", default: 8080)
        )

        Storage.storage().useEmulator(
            withHost: emulatorHost,
            port: emulatorPort(named: "BODYX_STORAGE_EMULATOR_PORT", default: 9199)
        )
    }

    static func callableURL(region: String, projectID: String, functionName: String) -> URL? {
        if usesEmulators {
            let port = emulatorPort(named: "BODYX_FUNCTIONS_EMULATOR_PORT", default: 5001)
            return URL(
                string: "http://\(emulatorHost):\(port)/\(projectID)/\(region)/\(functionName)"
            )
        }

        return URL(
            string: "https://\(region)-\(projectID).cloudfunctions.net/\(functionName)"
        )
    }

    private static func emulatorPort(named name: String, default defaultPort: Int) -> Int {
        guard let rawValue = ProcessInfo.processInfo.environment[name],
              let port = Int(rawValue),
              (1...65_535).contains(port) else {
            return defaultPort
        }
        return port
    }
}
