// BenahApp.swift
// The entry point: iOS starts the app here.
//
// 📘 Learning note
// `@main` marks where the app begins. `body` returns the first window (a Scene).
// We set up Firebase, create the shared objects once, and pass
// them down to every screen with `.environment(...)`.

import SwiftUI

@main
struct BenahApp: App {
    /// Passes push messages and links to Firebase phone login (see AppDelegate.swift).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: AppSession
    @State private var toasts = ToastCenter()
    /// Light / Dark / System from Profile → Preferences.
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    init() {
        AppEnvironment.configure()
        _session = State(initialValue: AppSession.make())
    }

    var body: some Scene {
        WindowGroup {
            // Order matters: `.toastHost()` must come BEFORE `.environment(toasts)`.
            // An environment value only reaches modifiers written above it (inside it).
            RootView()
                .toastHost()
                .environment(session)
                .environment(toasts)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    #if DEBUG
                    await EmulatorSupport.seedDemoIfRequested() // only with -BenahEmulatorDemo
                    #endif
                    await session.restore()
                    #if DEBUG
                    await EmulatorSupport.sendLiveDemoInviteIfRequested()
                    #endif
                }
                .onOpenURL { url in AppDelegate.handle(url) }
        }
    }
}
