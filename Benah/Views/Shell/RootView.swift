// RootView.swift
// Chooses the first screen from the login state and the user's role (task F6).
//
//   loading (and at least 1.6 s) -> SplashView (task A1)
//   signed out, first launch     -> OnboardingView (task A1)
//   signed out                   -> temporary log-in screen (A2/A3 replace it)
//   signed in, admin             -> administrator view (X1 replaces the placeholder)
//   signed in, member            -> main tabs

import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session
    /// Saved on the phone, so onboarding only shows the first time the app opens.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    /// Keeps the splash up long enough to be seen, even when sign-in restores instantly.
    @State private var splashMinimumElapsed = false

    var body: some View {
        Group {
            if session.state == .loading || !splashMinimumElapsed {
                SplashView()
            } else {
                switch session.state {
                case .signedIn where session.isAdmin:
                    AdminPlaceholderView()
                case .signedIn:
                    MainTabView()
                case .signedOut where !hasSeenOnboarding:
                    OnboardingView { hasSeenOnboarding = true }
                case .signedOut, .loading:
                    SignedOutPlaceholderView()
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: session.state)
        .animation(.easeInOut(duration: 0.3), value: splashMinimumElapsed)
        .animation(.easeInOut(duration: 0.3), value: hasSeenOnboarding)
        .task {
            try? await Task.sleep(for: .seconds(1.6))
            splashMinimumElapsed = true
        }
    }
}

/// Temporary until A2 / A3 (Log in) are built. Onboarding's Skip and Get started land here.
private struct SignedOutPlaceholderView: View {
    @State private var showGallery = false
    @State private var showBackendCheck = false
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    var body: some View {
        VStack(spacing: Space.s24) {
            Spacer()
            BenahLogoLockup()
            Text("Log in screens are tasks A2–A3.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button("Open design system") { showGallery = true }
                .buttonStyle(.benah(.primary))
            Button("Backend check") { showBackendCheck = true }
                .buttonStyle(.benah(.secondary))
            // Handy while testing task A1; remove when A2 replaces this screen.
            Button("Show onboarding again") { hasSeenOnboarding = false }
                .buttonStyle(.benah(.tertiary))
        }
        .padding(Space.s20)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .benahScreenBackground()
        .sheet(isPresented: $showGallery) { NavigationStack { DesignSystemGalleryView() } }
        .sheet(isPresented: $showBackendCheck) { NavigationStack { BackendCheckView() } }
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
