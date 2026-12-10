// EmulatorSupport.swift
// Debug builds only: lets the automated tests (BenahTests) run against the LOCAL
// Firebase emulators instead of the real project.
//
// 📘 Learning note
// The Firebase emulators are a copy of Auth + Firestore running on this Mac
// (`firebase emulators:exec …`). They use the same security rules
// (firebase/firestore.rules) but start empty and never touch real data, SMS or billing.
// Each test user gets its own FirebaseApp, so one test can act as several people at once
// and check that what one saves shows up live for the others.

#if DEBUG
import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

enum EmulatorSupport {
    static let host = "127.0.0.1"
    static let authPort = 9099
    static let firestorePort = 8080
    /// "demo-" projects never reach real Firebase servers.
    static let projectID = "demo-benah"

    /// True while XCTest is running the app.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Points the default Firebase app at the emulators (used when tests launch the app,
    /// so nothing the app does on launch reaches the real project).
    static func connectDefaultApp() {
        Auth.auth().useEmulator(withHost: host, port: authPort)
        Firestore.firestore().settings = emulatorSettings()
    }

    /// One signed-in test person on the emulators, with their own Firebase app.
    struct TestUser {
        let uid: String
        let email: String
        let store: FirestoreDataStore
        let auth: Auth
    }

    /// Creates a new account on the Auth emulator and signs it in, in its own Firebase app.
    static func makeUser(_ label: String) async throws -> TestUser {
        let name = "test-\(label)-\(UUID().uuidString.prefix(8))"
        let options = FirebaseOptions(googleAppID: "1:123456789012:ios:0123456789abcdef", gcmSenderID: "123456789012")
        options.projectID = projectID
        // Firebase checks the format (39 characters); the emulators accept any key.
        options.apiKey = "AIzaSyDemoKeyForLocalEmulatorOnly000000"
        FirebaseApp.configure(name: name, options: options)
        guard let app = FirebaseApp.app(name: name) else { throw DataStoreError.notFound }
        let auth = Auth.auth(app: app)
        auth.useEmulator(withHost: host, port: authPort)
        let db = Firestore.firestore(app: app)
        db.settings = emulatorSettings()
        let email = "\(name)@test.benah.app"
        let result = try await auth.createUser(withEmail: email, password: "Passw0rd123")
        return TestUser(uid: result.user.uid, email: email, store: FirestoreDataStore(db: db), auth: auth)
    }

    private static func emulatorSettings() -> FirestoreSettings {
        let settings = FirestoreSettings()
        settings.host = "\(host):\(firestorePort)"
        settings.isSSLEnabled = false
        settings.cacheSettings = MemoryCacheSettings()
        return settings
    }
}
#endif
