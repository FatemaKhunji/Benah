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
import UserNotifications
import FirebaseCore
import FirebaseAuth

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Only talk to Firebase once it has started.
    private var firebaseIsOn: Bool { FirebaseApp.app() != nil }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Start Firebase now that iOS has created the app (see AppEnvironment.startFirebase).
        AppEnvironment.startFirebase()
        // Banners while the app is open, and opening the right screen when one is tapped.
        UNUserNotificationCenter.current().delegate = self
        guard firebaseIsOn else { return true }
        // Real SMS: Firebase must check the request comes from this app before it sends
        // a code. It tries a silent push first (needs the paid Apple Developer Program and
        // an APNs key in Firebase); without one it opens a short reCAPTCHA page instead.
        // Don't set `isAppVerificationDisabledForTesting`: it skips that check, so only
        // fictional test numbers would work and real numbers would fail.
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

    // MARK: Device notifications (DeviceNotifications.swift)

    // Completion-handler versions on purpose: with the `async` versions iOS calls the
    // completion from a background thread, and tapping a notification crashed the app
    // before it opened (it went straight back to the Home Screen).

    /// Show the banner even while Benah is on screen.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    /// Tapped: open the invitation / Jam'iya / swap request it's about.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let groupId = info["groupId"] as? String ?? ""
        let module = info["module"] as? String ?? ""
        let kind = info["kind"] as? String ?? ""
        let notificationId = info["notificationId"] as? String ?? ""
        let referenceId = info["referenceId"] as? String ?? ""
        let adminKind = info["adminKind"] as? String ?? ""
        let reportId = info["reportId"] as? String ?? ""
        DispatchQueue.main.async {
            NotificationRouter.shared.open(userInfo: ["groupId": groupId, "module": module, "kind": kind,
                                                      "notificationId": notificationId, "referenceId": referenceId,
                                                      "adminKind": adminKind, "reportId": reportId])
            completionHandler()
        }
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
