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
//   signed in, deactivated       -> AccountDeactivatedView (an admin switched the account
//                                   off, task X3; nothing else until they reactivate it)
//   signed in, admin             -> AdminRootView (tasks X1–X4)
//   just signed up               -> Contacts + Notifications explainer (sign-up only)
//   signed in, member            -> main tabs
//
// Session (task A4): the login is remembered between launches (Firebase does this
// itself), so opening the app while logged in goes straight to Home, with no Face ID.
// Face ID is offered on the log-in screen only (after Sign out), see LogInView.

import SwiftUI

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
                case .signedIn where session.isDeactivated:
                    AccountDeactivatedView()
                case .signedIn where !faceIDAsked && BiometricService.isAvailable && SavedLogin.phone != nil:
                    FaceIDSetupView { enabled in
                        faceIDEnabled = enabled
                        faceIDAsked = true
                    }
                case .signedIn where session.isAdmin:
                    AdminRootView()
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
        .animation(.easeInOut(duration: 0.3), value: session.state)
        .animation(.easeInOut(duration: 0.3), value: splashMinimumElapsed)
        .animation(.easeInOut(duration: 0.3), value: faceIDAsked)
        .animation(.easeInOut(duration: 0.3), value: permissionsAsked)
        .animation(.easeInOut(duration: 0.3), value: session.isDeactivated)
        .task {
            try? await Task.sleep(for: .seconds(1.6))
            splashMinimumElapsed = true
        }
        // Follows the profile live, so an admin's Deactivate / Reactivate shows at once.
        .task(id: widgetUserId) {
            if let widgetUserId { await session.watchProfile(uid: widgetUserId) }
        }
        // Keeps the Up next widget current while signed in; empties it after Sign out.
        .task(id: widgetUserId) {
            if let widgetUserId {
                await UpNextSync.run(uid: widgetUserId, store: session.store)
            } else if session.state == .signedOut {
                UpNextSync.clear()
            }
        }
        // Today's Dynamic Island countdown can only start while the app is on screen.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { UpNextSync.appBecameActive() }
        }
    }
}
