// RootView.swift
// Chooses the first screen from the login state and the user's role (task F6).
//
//   loading              → launch logo
//   signed out           → temporary start screen (A1 Splash/Onboarding and A2 Log in replace it)
//   signed in, admin     → administrator view (X1 replaces the placeholder)
//   signed in, member    → main tabs

import SwiftUI

struct RootView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                // Same look as the system launch screen, so there's no flash.
                BenahLogo(size: 120)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .benahScreenBackground()
            case .signedIn where session.isAdmin:
                AdminPlaceholderView()
            case .signedIn:
                MainTabView()
            case .signedOut:
                SignedOutPlaceholderView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: session.state)
    }
}

/// Temporary until A1 (Splash & onboarding) and A2 (Log in) are built.
private struct SignedOutPlaceholderView: View {
    @State private var showGallery = false
    @State private var showBackendCheck = false

    var body: some View {
        VStack(spacing: Space.s24) {
            Spacer()
            BenahLogoLockup()
            Text("Sign-in screens are tasks A1–A3.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button("Open design system") { showGallery = true }
                .buttonStyle(.benah(.primary))
            Button("Backend check") { showBackendCheck = true }
                .buttonStyle(.benah(.secondary))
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
