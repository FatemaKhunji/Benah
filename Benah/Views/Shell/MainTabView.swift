// MainTabView.swift
// The main navigation (task F6).
//   • iPhone (compact width): 5 tabs with the floating Benah tab bar
//   • iPad (regular width):   NavigationSplitView: sidebar on the left, screen on the right
//
// 📘 Learning note: size classes
// SwiftUI tells us how much room there is with `horizontalSizeClass`:
// `.compact` = iPhone (and iPad in narrow split screen), `.regular` = iPad full screen.
// We switch layout on that instead of on "is this an iPad", so iPad multitasking works too.
//
// Feature branches replace the placeholder screens in `screen(for:)`.

import SwiftUI

struct MainTabView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Set once this phone has asked about notifications (sign-up screen or below).
    @AppStorage("permissionsAsked") private var permissionsAsked = false
    private var router: NotificationRouter { NotificationRouter.shared }
    @State private var selection: AppTab = .home
    /// Jam'iya screens with their own bottom button hide the tab bar (`.hidesBenahTabBar()`).
    @State private var tabBar = TabBarVisibility()
    /// Bumped when the open tab is tapped again; a new id gives that tab a fresh
    /// navigation stack, so whatever was opened inside it closes and its first screen shows.
    @State private var stackIDs: [AppTab: Int] = [:]

    var body: some View {
        Group {
            if sizeClass == .regular {
                splitLayout
            } else {
                tabLayout
            }
        }
        // A Lammah going ahead without me: stay in or leave, whichever screen I'm on.
        .lammahDateFitPrompt()
        // "You're offline" at the top of every screen while there's no connection.
        .overlay(alignment: .top) {
            if !Connectivity.shared.isOnline {
                OfflineBar()
                    .padding(.top, Space.s4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: Connectivity.shared.isOnline)
        // Device notifications for this account while the app runs, and this device's
        // registration (for remote push later). Asks about notifications only on a new phone.
        .task(id: session.userId) {
            guard let uid = session.userId else { return }
            // Paused features and announcements from the admin's Manage tab (task X5).
            FeatureFlags.shared.start(store: session.store)
            FeatureFlags.shared.accountCreatedAt = session.currentUser?.createdAt
            LocalNotifier.shared.isMuted = { [session] groupId in
                session.currentUser?.hasMuted(groupId) ?? false
            }
            LocalNotifier.shared.allows = { [session] event in
                !event.isReminder || session.currentUser?.wantsNotifications(about: .paymentReminders) ?? true
            }
            LocalNotifier.shared.start(userId: uid, notifications: session.notifications)
            // First log in on a new phone (no sign-up here, so the permissions screen never
            // showed): ask about notifications once, with iOS's own pop-up.
            if !permissionsAsked {
                permissionsAsked = true
                await NotificationPermission.requestIfNeeded()
            }
            await DeviceRegistry.register(userId: uid, store: session.store)
        }
        // A tapped notification: show the group's tab (that tab's home screen opens the group).
        // `initial`: the tap may have opened the app, before this screen existed.
        .onChange(of: router.pendingJamiyaId, initial: true) { _, id in
            if id != nil { selection = .jamiya }
        }
        // Same for a Lammah: show the Lammah tab (LammahHomeView opens it).
        .onChange(of: router.pendingLammahId) { _, id in
            if id != nil { selection = .lammah }
                                              }                                 
        .onChange(of: router.pendingQattahId) { _, id in
            if id != nil { selection = .qattah }
        }
        // A "Benah Team replied" notification: show the Profile tab (ProfileView opens Your questions).
        .onChange(of: router.pendingQuestions) { _, on in
            if on { selection = .profile }
        }
    }

    // MARK: iPhone

    private var tabLayout: some View {
        ZStack(alignment: .bottom) {
            // The system TabView keeps each tab alive; we hide its own bar.
            TabView(selection: $selection) {
                ForEach(AppTab.allCases) { tab in
                    NavigationStack {
                        screen(for: tab)
                    }
                    // Home slides back on its own (HomeView's popToRoot); the other tabs
                    // get a fresh stack.
                    .id(tab == .home ? 0 : stackIDs[tab, default: 0])
                    .tag(tab)
                    .toolbar(.hidden, for: .tabBar)
                }
            }

            if !tabBar.isHidden {
                BenahTabBar(selection: $selection) { tab in
                    // Tapped the tab you're on: back to its first screen.
                    stackIDs[tab, default: 0] += 1
                }
                    .padding(.bottom, Space.s4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(tabBar)
        .ignoresSafeArea(.keyboard)
    }

    // MARK: iPad

    private var splitLayout: some View {
        NavigationSplitView {
            List(AppTab.allCases, selection: sidebarSelection) { tab in
                Label {
                    Text(tab.title).benahFont(.bodyMStrong)
                } icon: {
                    BenahIconView(tab.icon, size: 22).foregroundStyle(Color.benah.brandNavy)
                }
                .tag(tab)
            }
            .navigationTitle("Benah")
        } detail: {
            NavigationStack {
                screen(for: selection)
            }
            .id(selection) // fresh navigation history per section
        }
        .tint(Color.benah.brandNavy)
    }

    /// The List needs an optional selection; this bridges it to our non-optional one.
    private var sidebarSelection: Binding<AppTab?> {
        Binding(get: { selection }, set: { if let tab = $0 { selection = tab } })
    }

    // MARK: Screens

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView(selectedTab: $selection, popToRoot: stackIDs[.home, default: 0])
        case .jamiya: JamiyaHomeView()
        case .lammah: LammahHomeView()
        case .qattah: QattahHomeView()
        case .profile: ProfileView()
        }
    }
}

/// Placeholder screen shown until a feature is built.
struct ComingSoonView: View {
    let title: String
    var module: Module? = nil
    /// Defaults to the module's icon.
    var icon: BenahIcon? = nil
    /// Defaults to the module's tagline.
    var message: String? = nil
    let note: String

    var body: some View {
        EmptyStateView(icon: icon ?? module?.icon ?? .info, module: module,
                       title: LocalizedStringKey(title),
                       message: LocalizedStringKey(message ?? module?.tagline ?? ""))
            .overlay(alignment: .bottom) {
                StatusBadge("Coming soon · \(note)", tone: .info).padding(.bottom, 120)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .benahScreenBackground()
            .navigationTitle(title)
    }
}
