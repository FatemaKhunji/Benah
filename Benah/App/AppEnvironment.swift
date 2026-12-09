// AppEnvironment.swift
// Decides at launch whether the app talks to Firebase or uses sample data.
//
// 📘 Learning note
// Firebase needs a settings file, GoogleService-Info.plist, downloaded from the
// Firebase console. We deliberately keep that file OUT of GitHub (.gitignore),
// so each developer drops their own copy into the Benah/ folder.
//   • File present  → real Firebase backend
//   • File missing  → sample data, so the app still runs (handy for UI work)

import Foundation
import FirebaseCore

enum Backend: String {
    case firebase = "Firebase"
    case sample = "Sample data"
}

enum AppEnvironment {
    /// True when GoogleService-Info.plist is inside the app.
    static var hasFirebaseConfig: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    /// Call once at launch. Returns which backend the app will use.
    static func configure() -> Backend {
        FontRegistration.registerBundledFonts()
        guard hasFirebaseConfig else {
            #if DEBUG
            print("ℹ️ GoogleService-Info.plist not found: running with SAMPLE DATA.")
            return .sample
            #else
            // A release build must use real data: never ship the sample accounts.
            fatalError("GoogleService-Info.plist is missing from the release build.")
            #endif
        }
        // Firebase itself starts a moment later, in AppDelegate (see `startFirebase()`).
        return .firebase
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
    }

    /// True inside Xcode's preview canvas (never use Firebase there).
    static var isPreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}
