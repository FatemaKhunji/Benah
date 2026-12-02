// RootView.swift
// Chooses the first screen from the login state and the user's role (task F6).
//
//   loading (and at least 1.6 s) -> SplashView (task A1)
//   first launch on this phone   -> OnboardingView (task A1), signed in or not
//   signed out                   -> AuthFlowView: Welcome → create account / log in (A2/A3)
//   signed in, no profile yet    -> "Nice to meet you" (new user who closed the app
//                                   before giving their name)
//   signed in, Face ID on, locked-> LockView (A4)
//   signed in, never asked       -> "Unlock Benah with Face ID?" (once per phone)
//   signed in, admin             -> administrator view (X1 replaces the placeholder)
//
// Session (task A4): the login is remembered between launches (Firebase does this
// itself; the sample backend saves it too), so the log-in screens only appear the first
// time and after Sign out. With Face ID on, the app locks when it opens and when it
// comes back after more than a minute in the background.
//   signed in, member            -> main tabs

import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    /// Saved on the phone, so onboarding only shows the first time the app opens.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    /// Keeps the splash up long enough to be seen, even when sign-in restores instantly.
    @State private var splashMinimumElapsed = false
    /// Face ID settings (Profile & settings, task A5, can switch these too).
    @AppStorage("faceIDEnabled") private var faceIDEnabled = false
    @AppStorage("faceIDAsked") private var faceIDAsked = false
    /// Starts locked; a fresh log in unlocks it (see onChange below).
    @State private var isLocked = true
    @State private var backgroundedAt: Date?
    @Environment(\.scenePhase) private var scenePhase

    /// Lock again after this long in the background.
    private let relockAfter: TimeInterval = 60

    var body: some View {
        Group {
            if session.state == .loading || !splashMinimumElapsed {
                SplashView()
            } else if !hasSeenOnboarding {
                // Shown before anything else the first time the app opens.
                OnboardingView { hasSeenOnboarding = true }
            } else {
                switch session.state {
                case .signedIn where session.needsProfile:
                    NavigationStack {
                        NameView(userId: session.userId ?? "",
                                 phone: session.auth.currentPhoneNumber ?? "",
                                 session: session)
                    }
                case .signedIn where faceIDEnabled && isLocked:
                    LockView { isLocked = false }
                case .signedIn where !faceIDAsked && BiometricService.isAvailable:
                    FaceIDSetupView { enabled in
                        faceIDEnabled = enabled
                        faceIDAsked = true
                        isLocked = false
                    }
                case .signedIn where session.isAdmin:
                    AdminPlaceholderView()
                case .signedIn:
                    MainTabView()
                case .signedOut, .loading:
                    AuthFlowView()
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: session.state)
        .animation(.easeInOut(duration: 0.3), value: splashMinimumElapsed)
        .animation(.easeInOut(duration: 0.3), value: hasSeenOnboarding)
        .animation(.easeInOut(duration: 0.3), value: isLocked)
        .animation(.easeInOut(duration: 0.3), value: faceIDAsked)
        .onChange(of: session.state) { old, new in
            // Just logged in with a code or password: no need for Face ID as well.
            if old == .signedOut && new == .signedIn { isLocked = false }
            if new == .signedOut { isLocked = true }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                backgroundedAt = .now
            case .active:
                if let since = backgroundedAt, Date.now.timeIntervalSince(since) > relockAfter {
                    isLocked = true
                }
                backgroundedAt = nil
            default:
                break
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(1.6))
            splashMinimumElapsed = true
        }
    }
}

/// Temporary until X1 (Admin sign-in & overview) is built.
private struct AdminPlaceholderView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        NavigationStack {
            EmptyStateView(icon: .shield,
                           title: "Administrator",
                           message: "You're signed in as staff. The admin overview, reports and account tools are tasks X1–X4.",
                           primary: ("Sign out", { session.signOut() }))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .benahScreenBackground()
                .navigationTitle("Admin")
        }
    }
}

#Preview {
    RootView()
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
