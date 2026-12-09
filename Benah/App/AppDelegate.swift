// AppDelegate.swift
// A small helper that passes a few iOS system messages on to Firebase phone login.
//
// 📘 Learning note: why a SwiftUI app needs an "app delegate"
// Before Firebase sends a code, it checks that it can receive Apple's silent
// "push" messages (they prove the request really comes from our app). SwiftUI
// apps don't hand those messages to Firebase by themselves, so Firebase shows:
//   "If app delegate swizzling is disabled, remote notifications … need to be
//    forwarded to FirebaseAuth's canHandleNotification method."
// This class forwards three things to Firebase Auth:
//   1. the device's push token,
//   2. incoming silent pushes,
//   3. links that open the app (used by the reCAPTCHA fallback check).
// `@UIApplicationDelegateAdaptor` in BenahApp.swift plugs it in.

import UIKit
import FirebaseCore
import FirebaseAuth

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Only talk to Firebase when it was set up (sample-data mode has no Firebase).
    private var firebaseIsOn: Bool { FirebaseApp.app() != nil }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Start Firebase now that iOS has created the app (see AppEnvironment.startFirebase).
        AppEnvironment.startFirebase()
        guard firebaseIsOn else { return true }
        #if DEBUG
        // Lets Firebase *test* numbers sign in without an Apple push or reCAPTCHA check.
        // Only works with the fictional numbers you list in the Firebase console.
        Auth.auth().settings?.isAppVerificationDisabledForTesting = true
        #endif
        // Ask iOS for a push token (no permission pop-up: silent pushes don't need one).
        application.registerForRemoteNotifications()
        return true
    }

    // 1. The push token.
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard firebaseIsOn else { return }
        Auth.auth().setAPNSToken(deviceToken, type: .unknown)
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Normal in the Simulator and without a paid Apple account: Firebase then
        // falls back to a reCAPTCHA check (or skips it for test numbers).
        print("ℹ️ No push token: \(error.localizedDescription)")
    }

    // 2. Silent pushes.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        if firebaseIsOn, Auth.auth().canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }
        completionHandler(.noData)
    }

    // 3. Links that open the app (reCAPTCHA comes back this way).
    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        Self.handle(url)
    }

    /// SwiftUI delivers links through `.onOpenURL`, so BenahApp calls this too.
    @discardableResult
    static func handle(_ url: URL) -> Bool {
        FirebaseApp.app() != nil && Auth.auth().canHandle(url)
    }
}
