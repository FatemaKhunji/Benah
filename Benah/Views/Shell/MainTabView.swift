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
    /// Jam'iya screens with their own bottom button hide the tab bar (`.hidesBenahTabBar()`).
    @State private var tabBar = TabBarVisibility()
    /// Inner screens inside a Lammah hide the floating tab bar, as in Figma.
    @State private var chrome = TabBarChrome()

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
                    tabRoot(for: tab)
                        .tag(tab)
                        .toolbar(.hidden, for: .tabBar)
                }
            }

            if !tabBar.isHidden && !(selection == .lammah && chrome.isHidden) {
                BenahTabBar(selection: $selection)
                    .padding(.bottom, Space.s4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: chrome.isHidden)
        .environment(tabBar)
        .environment(chrome)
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
            tabRoot(for: selection)
                .id(selection) // fresh navigation history per section
        }
        .environment(chrome)
        .tint(Color.benah.brandNavy)
    }

    /// The List needs an optional selection; this bridges it to our non-optional one.
    private var sidebarSelection: Binding<AppTab?> {
        Binding(get: { selection }, set: { if let tab = $0 { selection = tab } })
    }

    // MARK: Screens

    /// Each tab's top screen inside its own NavigationStack.
    /// Lammah brings its own NavigationStack (LammahTab), so it isn't wrapped twice.
    @ViewBuilder
    private func tabRoot(for tab: AppTab) -> some View {
        if tab == .lammah {
            LammahTab()
        } else {
            NavigationStack {
                screen(for: tab)
            }
        }
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomePlaceholder()
        case .jamiya: JamiyaHomeView()
        case .lammah: LammahTab()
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

/// Home until task H1, plus the shared "Join with code" (keep it when H1 builds Home).
private struct HomePlaceholder: View {
    @State private var showJoin = false

    var body: some View {
        ComingSoonView(title: "Home", icon: .home, message: "", note: "Task H1")
            .safeAreaInset(edge: .top) {
                joinWithCode
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s8)
                    .frame(maxWidth: 700)
            }
            .sheet(isPresented: $showJoin) { JoinWithCodeFlow() }
    }

    /// One "Join with code" for every module: the code tells the app which group it is.
    private var joinWithCode: some View {
        Button { showJoin = true } label: {
            HStack(spacing: Space.s12) {
                BenahIconView(.link, size: 20)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.brandNavyTint, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Join with code").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Got a code from a host? Enter it here.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
            .benahCard(padding: Space.s12)
        }
        .buttonStyle(.plain)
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
