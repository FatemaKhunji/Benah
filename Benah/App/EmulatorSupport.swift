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

    /// Launch argument for checking screens by hand on the simulator against the local
    /// emulators (demo account + a pending invitation). Debug builds only; the real
    /// project, real SMS and real data are never used in this mode.
    static let demoArgument = "-BenahEmulatorDemo"
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains(demoArgument) }

    /// Demo mode: signs the app in as "Fatima Demo" on the emulators, with one Jam'iya she hosts
    /// and one invitation from "Huda" waiting for him. Does nothing outside demo mode.
    static func seedDemoIfRequested() async {
        guard isDemo else { return }
        // Already the demo account from an earlier launch: keep it.
        if Auth.auth().currentUser?.email?.hasSuffix("@test.benah.app") == true { return }
        // An older session left in the simulator's keychain: not valid on the emulators.
        try? Auth.auth().signOut()
        // The signed-in app uses the project id from GoogleService-Info.plist (on the emulators).
        let project = FirebaseApp.app()?.options.projectID ?? projectID
        do {
            let huda = try await makeUser("huda", project: project)
            let hudaProfile = AppUser(id: huda.uid, firstName: "Huda", surname: "Ali", phone: "55228243")
            try await huda.store.set(hudaProfile, at: FirestorePath.user(huda.uid))
            try? await huda.store.set(PhoneIndexEntry(id: "55228243", userId: huda.uid),
                                     at: FirestorePath.phoneIndex("55228243"))
            // A number already linked by an earlier demo run stays with that account (the rules
            // don't let anyone take over a number), so these two writes may be refused.
            let sara = try await makeUser("sara", project: project)
            let saraProfile = AppUser(id: sara.uid, firstName: "Sara", surname: "Hasan", phone: "55553695")
            try await sara.store.set(saraProfile, at: FirestorePath.user(sara.uid))
            try? await sara.store.set(PhoneIndexEntry(id: "55553695", userId: sara.uid),
                                     at: FirestorePath.phoneIndex("55553695"))

            let email = "demo-\(UUID().uuidString.prefix(8))@test.benah.app"
            let me = try await Auth.auth().createUser(withEmail: email, password: "Passw0rd123").user.uid
            let store = FirestoreDataStore()
            let meProfile = AppUser(id: me, firstName: "Fatima", surname: "Demo", phone: "39000002")
            try await store.set(meProfile, at: FirestorePath.user(me))

            let mine = JamiyaService(store: store, me: meProfile)
            let office = try await mine.create(name: "Office Circle", description: "", memberCount: 4,
                                               monthly: Money(dinars: 50), startDate: BenahTime.today)
            let hudas = JamiyaService(store: huda.store, me: hudaProfile)
            let family = try await hudas.create(name: "Family Jam'iya", description: "", memberCount: 5,
                                                monthly: Money(dinars: 100), startDate: BenahTime.today)
            try await hudas.invite([me], to: family.id)
            // Huda and Sara invited to Fatima's Office Circle, not answered: the reminder bell.
            try await mine.invite([huda.uid, sara.uid], to: office.id)
            // Weekend Circle (Sara hosts, starts next month): everyone has a turn and Huda
            // has asked Fatima to swap (her turn 2 for Fatima's turn 3).
            let saras = JamiyaService(store: sara.store, me: saraProfile)
            let nextMonth = BenahTime.calendar.date(byAdding: .month, value: 1, to: BenahTime.today)!
            let weekend = try await saras.create(name: "Weekend Circle", description: "", memberCount: 3,
                                                 monthly: Money(dinars: 30), startDate: nextMonth)
            try await saras.invite([huda.uid, me], to: weekend.id)
            try await hudas.acceptInvitation(weekend.id)
            try await mine.acceptInvitation(weekend.id)
            try await saras.chooseTurn(1, in: weekend.id)
            try await hudas.chooseTurn(2, in: weekend.id)
            try await mine.chooseTurn(3, in: weekend.id)
            try await hudas.requestTurnSwap(3, in: weekend.id, message: "My salary comes later that month")
            demoInviter = (saras, me)
        } catch {
            print("Demo seed failed: \(error)")
        }
    }

    /// Sara, kept for the live-notification demo below.
    nonisolated(unsafe) private static var demoInviter: (JamiyaService, String)?

    /// With `-BenahDemoLiveInvite` as well: 15 seconds after launch Sara invites Fatima to a new
    /// Jam'iya while the app runs, to check the local device notification and opening it.
    static func sendLiveDemoInviteIfRequested() async {
        guard isDemo, ProcessInfo.processInfo.arguments.contains("-BenahDemoLiveInvite") else { return }
        if demoInviter == nil {
            // Already seeded by an earlier launch: make a Sara for this run.
            guard let me = Auth.auth().currentUser?.uid,
                  let project = FirebaseApp.app()?.options.projectID,
                  let sara = try? await makeUser("sara", project: project) else { return }
            let profile = AppUser(id: sara.uid, firstName: "Sara", surname: "Hasan", phone: "55553695")
            try? await sara.store.set(profile, at: FirestorePath.user(sara.uid))
            demoInviter = (JamiyaService(store: sara.store, me: profile), me)
        }
        guard let (sara, me) = demoInviter else { return }
        try? await Task.sleep(for: .seconds(15))
        if let club = try? await sara.create(name: "Book Club", description: "", memberCount: 4,
                                             monthly: Money(dinars: 20), startDate: BenahTime.today) {
            try? await sara.invite([me], to: club.id)
        }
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
    /// `project`: the emulator keeps each project id's data apart. Tests use "demo-benah";
    /// demo mode passes the app's own id so its people share data with the signed-in app.
    /// Either way the app is pointed at the local emulators before it is used.
    static func makeUser(_ label: String, project: String = projectID) async throws -> TestUser {
        let name = "test-\(label)-\(UUID().uuidString.prefix(8))"
        let options = FirebaseOptions(googleAppID: "1:123456789012:ios:0123456789abcdef", gcmSenderID: "123456789012")
        options.projectID = project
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
