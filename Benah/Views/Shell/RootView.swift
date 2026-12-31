// RootView.swift
// Chooses the first screen from the login state and the user's role (task F6).
//
//   loading (and at least 1.6 s) -> SplashView (task A1)
//   signed out                   -> AuthFlowView: Onboarding (logo waves hello, feature
//                                   cards, Create account / I already have an account)
//   signed in, no profile yet    -> "Nice to meet you" (new user who closed the app
//                                   before giving their name)
//   signed in, Face ID never asked-> "Log in with Face ID next time?" (once per phone,
//                                   after a password log in or sign-up)
//   signed in, admin             -> AdminRootView (tasks X1–X4)
//   just signed up               -> Contacts + Notifications explainer (sign-up only)
//   signed in, member            -> main tabs
//
// Session (task A4): the login is remembered between launches (Firebase does this
// itself), so opening the app while logged in goes straight to Home, with no Face ID.
// Face ID is offered on the log-in screen only (after Sign out), see LogInView.

import SwiftUI
import UserNotifications

struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    /// Keeps the splash up long enough to be seen, even when sign-in restores instantly.
    @State private var splashMinimumElapsed = false
    /// Face ID settings (Profile & settings, task A5, can switch these too).
    @AppStorage("faceIDEnabled") private var faceIDEnabled = false
    @AppStorage("faceIDAsked") private var faceIDAsked = false
    /// Contacts + notifications explained once after sign-up (PermissionsView).
    @AppStorage("permissionsAsked") private var permissionsAsked = false
    /// App lock (Profile → Privacy & security): saved with the account. The PIN stays on this phone.
    private var appLockEnabled: Bool { session.appLockOn }
    /// Starts locked when the app opens with App lock on; locks again after the background.
    @State private var isLocked = UserDefaults.standard.bool(forKey: "appLockEnabled")
    /// Set once the person has made a PIN on this phone (or turned the lock off).
    @State private var pinGateDone = false

    private var lockReady: Bool { appLockEnabled && BenahPIN.hasPIN(for: session.userId ?? "") }
    private var needsPINHere: Bool {
        appLockEnabled && !pinGateDone && !BenahPIN.hasPIN(for: session.userId ?? "")
    }

    /// The account the widget shows, or nil when nobody is signed in.
    private var widgetUserId: String? {
        session.state == .signedIn ? session.userId : nil
    }

    var body: some View {
        Group {
            if session.state == .loading || !splashMinimumElapsed {
                SplashView()
            } else {
                switch session.state {
                case .signedIn where session.needsProfile:
                    NavigationStack {
                        NameView(userId: session.userId ?? "",
                                 phone: session.auth.currentPhoneNumber ?? "",
                                 session: session)
                    }
                case .signedIn where needsPINHere:
                    PINSetupGateView { pinGateDone = true
                    }
                case .signedIn where !faceIDAsked && BiometricService.isAvailable && SavedLogin.phone != nil:
                    FaceIDSetupView { enabled in
                        faceIDEnabled = enabled
                        faceIDAsked = true
                    }
                case .signedIn where session.isAdmin:
                    // A fresh admin screen for each account: nothing is kept from the last admin
                    // (their tab, their super admin status).
                    AdminRootView()
                        .id(session.userId)
                        // Admins have no member notifications list, so no number on the app
                        // icon either (29 Dec, Sarah).
                        .task { try? await UNUserNotificationCenter.current().setBadgeCount(0) }
                case .signedIn where session.isNewSignUp && !permissionsAsked:
                    PermissionsView {
                        permissionsAsked = true
                        session.isNewSignUp = false
                    }
                case .signedIn:
                    MainTabView()
                case .signedOut, .loading:
                    AuthFlowView()
                }
            }
        }
        // e.g. a deactivated admin account was signed out (task X3)
        .alert("Account deactivated", isPresented: Binding(
            get: { session.signOutNotice != nil },
            set: { if !$0 { session.signOutNotice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.signOutNotice ?? "")
        }
        .animation(.easeInOut(duration: 0.3), value: session.state)
        .animation(.easeInOut(duration: 0.3), value: splashMinimumElapsed)
        .animation(.easeInOut(duration: 0.3), value: faceIDAsked)
        .animation(.easeInOut(duration: 0.3), value: permissionsAsked)
        .task {
            try? await Task.sleep(for: .seconds(1.6))
            splashMinimumElapsed = true
        }
        // Keeps the Up next widget current while signed in; empties it after Sign out.
        .task(id: widgetUserId) {
            if let widgetUserId {
                await UpNextSync.run(uid: widgetUserId, store: session.store)
            } else if session.state == .signedOut {
                UpNextSync.clear()
            }
        }
        // Payment reminders follow my mute and Preferences choices.
        .onChange(of: session.currentUser, initial: true) { _, user in JamiyaReminders.userChanged(user) }
        // Today's Dynamic Island countdown can only start while the app is on screen.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { UpNextSync.appBecameActive() }
            if phase == .background, lockReady { isLocked = true }
        }
        // Signed out: nothing to lock (logging in is the check).
        .onChange(of: session.state) { _, state in
            if state != .signedIn { isLocked = false }
        }
        // The lock is saved with the account: when the profile loads, lock or unlock to match it.
        .onChange(of: session.currentUser?.id, initial: true) { _, id in
            guard id != nil else { return }
            UserDefaults.standard.set(appLockEnabled, forKey: "appLockEnabled")
            pinGateDone = false
            isLocked = lockReady
        }
        .overlay {
            if isLocked && appLockEnabled && session.state == .signedIn {
                AppLockView(name: session.currentUser?.firstName ?? "", userId: session.userId ?? "") {
                    isLocked = false
                } onPINRemoved: {
                    // Forgot PIN: straight to choosing a new one (PINSetupGateView).
                    pinGateDone = false
                    isLocked = false
                }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: isLocked)
    }
}
