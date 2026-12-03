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
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selection: AppTab = .home

    var body: some View {
        if sizeClass == .regular {
            splitLayout
        } else {
            tabLayout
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
                    .tag(tab)
                    .toolbar(.hidden, for: .tabBar)
                }
            }

            BenahTabBar(selection: $selection)
                .padding(.bottom, Space.s4)
        }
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
        case .home:
            ComingSoonView(title: "Home", icon: .home, message: "", note: "Task H1")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        // The notifications list is task H2: the bell does nothing yet.
                        NotificationBell(unreadCount: 0) {}
                    }
                }
        case .jamiya: ComingSoonView(title: "Jam'iya", module: .jamiya, note: "Tasks J1–J9")
        case .lammah: ComingSoonView(title: "Lammah", module: .lammah, note: "Tasks L1–L8")
        case .qattah: ComingSoonView(title: "Qattah", module: .qattah, note: "Tasks Q1–Q6, R1–R4")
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

#Preview("iPhone") {
    MainTabView()
        .environment(AppSession.preview)
        .environment(ToastCenter())
}

#Preview("iPad", traits: .landscapeLeft) {
    MainTabView()
        .environment(\.horizontalSizeClass, .regular)
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
