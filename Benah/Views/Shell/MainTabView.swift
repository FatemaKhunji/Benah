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
    @State private var tabBar = TabBarVisibility()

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

            // Screens with their own bottom button hide the tab bar (`.hidesBenahTabBar()`).
            if !tabBar.isHidden {
                BenahTabBar(selection: $selection)
                    .padding(.bottom, Space.s4)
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
        case .home: PlaceholderHomeView()
        case .jamiya: JamiyaHomeView()
        case .lammah: ComingSoonView(title: "Lammah", module: .lammah, note: "Tasks L1–L8")
        case .qattah: ComingSoonView(title: "Qattah", module: .qattah, note: "Tasks Q1–Q6, R1–R4")
        case .profile: PlaceholderProfileView()
        }
    }
}

/// Placeholder screen shown until a feature is built.
struct ComingSoonView: View {
    let title: String
    var module: Module? = nil
    let note: String

    var body: some View {
        EmptyStateView(icon: module?.icon ?? .info, module: module,
                       title: LocalizedStringKey(title),
                       message: LocalizedStringKey(module?.tagline ?? ""))
            .overlay(alignment: .bottom) {
                StatusBadge("Coming soon · \(note)", tone: .info).padding(.bottom, 120)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .benahScreenBackground()
            .navigationTitle(title)
    }
}

/// Temporary Home (task H1 replaces it). Shows live data, so you can see the backend working.
private struct PlaceholderHomeView: View {
    @Environment(AppSession.self) private var session
    @State private var viewModel: PlaceholderHomeViewModel?
    @State private var showNotificationsInfo = false
    @State private var showJoin = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                header
                joinWithCode
                SectionHeader("Your Jam'iyas")
                if let viewModel {
                    LoadStateView(viewModel.jamiyas) { jamiyas in
                        VStack(spacing: Space.s12) {
                            ForEach(jamiyas) { JamiyaSummaryCard(jamiya: $0) }
                        }
                    } empty: {
                        EmptyStateView(icon: .jamiya, module: .jamiya,
                                       title: "No Jam'iya yet",
                                       message: "Start a savings circle with people you trust, or join one with a code from the host.")
                    } loading: {
                        VStack(spacing: Space.s12) {
                            SkeletonBlock(height: 88, cornerRadius: Radius.lg)
                            SkeletonBlock(height: 88, cornerRadius: Radius.lg)
                        }
                    }
                }
                StatusBadge("Backend: \(session.backend.rawValue)", tone: .brand)
                    .padding(.top, Space.s8)
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 120) // room for the floating tab bar
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .trackScreen("Home")
        .alert("The notifications list is task H2", isPresented: $showNotificationsInfo) {}
        .sheet(isPresented: $showJoin) { JoinWithCodeFlow() }
        .task(id: session.userId) {
            let model = PlaceholderHomeViewModel(session: session)
            viewModel = model
            await model.start()
        }
    }

    /// One "Join with code" for every module: the code tells the app which group it is.
    /// (Keep this when H1 replaces the placeholder Home.)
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

    private var header: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: session.currentUser?.initials ?? "?", tone: .navy)
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome back").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                Text(session.currentUser?.firstName ?? "Welcome").benahFont(.title2)
            }
            Spacer()
            NotificationBell(unreadCount: viewModel?.unreadCount ?? 0) {
                showNotificationsInfo = true
            }
        }
    }
}

private struct JamiyaSummaryCard: View {
    let jamiya: Jamiya

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text(jamiya.name).benahFont(.title3)
                Spacer()
                StatusBadge(jamiya.status.rawValue.capitalized,
                            tone: jamiya.status == .active ? .success : .warning)
            }
            Text("\(jamiya.monthlyContribution.formatted()) a month · \(jamiya.memberIds.count)/\(jamiya.memberCount) members")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .benahCard()
    }
}

/// Temporary Profile (task A5 replaces it).
private struct PlaceholderProfileView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        List {
            Section {
                HStack(spacing: Space.s12) {
                    AvatarView(initials: session.currentUser?.initials ?? "?", tone: .navy, size: .large)
                    VStack(alignment: .leading) {
                        Text(session.currentUser?.fullName ?? "New user").benahFont(.title3)
                        Text("+973 \(session.currentUser?.phone ?? "")").benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
            Section("Developer") {
                NavigationLink("Design system") { DesignSystemGalleryView() }
                NavigationLink("Backend check") { BackendCheckView() }
            }
            Section {
                Button("Sign out", role: .destructive) { session.signOut() }
            }
        }
        .navigationTitle("Profile")
        .trackScreen("Profile")
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 80) }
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
