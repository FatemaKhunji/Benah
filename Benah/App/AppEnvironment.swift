// AppEnvironment.swift
// Checks at launch that Firebase is set up, and starts it.
//
// 📘 Learning note
// Firebase needs a settings file, GoogleService-Info.plist, downloaded from the
// Firebase console. We deliberately keep that file OUT of GitHub (.gitignore),
// so each developer drops their own copy into the Benah/ folder. Without it the
// app stops at launch with a message saying so: there is no offline or demo mode.

import Foundation
import FirebaseCore

enum AppEnvironment {
    /// True when GoogleService-Info.plist is inside the app.
    static var hasFirebaseConfig: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    /// Call once at launch, before anything else.
    static func configure() {
        FontRegistration.registerBundledFonts()
        guard hasFirebaseConfig else {
            fatalError("GoogleService-Info.plist is missing. Download it from the Firebase console (project benah-34f97) and add it to the Benah/ folder.")
        }
        // Firebase itself starts a moment later, in AppDelegate (see `startFirebase()`).
    }

    /// Starts Firebase. AppDelegate calls this as soon as the app has launched.
    ///
    /// 📘 Learning note: why not start Firebase here in `configure()`?
    /// `configure()` runs in BenahApp's init, and on iOS 27 that happens before iOS
    /// has created the app object (`UIApplication`). Firebase Auth starts the moment
    /// Firebase does, looks for the app, finds none, and quietly skips setting up
    /// phone login. Every number then failed with "remote notifications … need to be
    /// forwarded to FirebaseAuth". Starting Firebase after launch fixes that.
    static func startFirebase() {
        guard hasFirebaseConfig, FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
        #if DEBUG
        // Automated tests: use the local emulators, never the real project.
        if EmulatorSupport.isRunningTests || EmulatorSupport.isDemo { EmulatorSupport.connectDefaultApp() }
        #endif
    }

    /// True inside Xcode's preview canvas (never use Firebase there).
    static var isPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}
