// HomeView.swift
// Task H1 – Home screen (Fatima Alrafaei).
// Figma: "Home_FatimaAlrafaei_202406461" and "Home-NewAccountWelcome_FatimaAlrafaei_202406461".
//
// Layout, top to bottom:
//   Header           avatar (→ Profile tab) · "Hello, Fatima" · bell (→ Notifications, H2)
//   Your activities  three module tiles (→ that module's tab)
//   Your people      "Add" + faces, "See all"
//   In progress      one card with a row per running Jam'iya / Lammah / Qattah
//
// A new account (no groups yet) sees the welcome version instead of the last two sections.
//
// 📘 Learning note: why the view gets `selectedTab`
// The tiles and rows need to jump to another tab. The tab selection lives in
// MainTabView, so it hands us a `Binding` to it. Setting `selectedTab = .lammah`
// here changes the tab there.

import SwiftUI

struct HomeView: View {
    @Binding var selectedTab: AppTab

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    /// Bumped by "Try again": restarts the `.task` below, so old listeners are closed first.
    @State private var reloadToken = 0
    @State private var viewModel: HomeViewModel?
    @State private var showNotifications = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                if let viewModel {
                    header(viewModel)
                    if let error = viewModel.errorMessage {
                        ErrorStateView(message: error) { reloadToken += 1 }
                    } else if viewModel.isLoading {
                        loading
                    } else if viewModel.isNewAccount {
                        welcome(viewModel)
                    } else {
                        activitiesSection(viewModel)
                        peopleSection(viewModel)
                        inProgressSection(viewModel)
                    }
                } else {
                    loading
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s4)
            .padding(.bottom, 120) // room for the floating tab bar
            .frame(maxWidth: 700)  // stays readable on iPad
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showNotifications) {
            NotificationsView { module in
                // Tapping a notification opens its module's tab.
                showNotifications = false
                if let module { selectedTab = AppTab(module) }
            }
        }
        .trackScreen("Home")
        .task(id: "\(session.userId ?? "")#\(reloadToken)") {
            // Keep the same view model when coming back to this screen (no skeleton flash).
            let model = viewModel ?? HomeViewModel(session: session)
            viewModel = model
            await model.start()
        }
    }

    // MARK: - Header

    private func header(_ viewModel: HomeViewModel) -> some View {
        HStack(spacing: Space.s12) {
            Button { selectedTab = .profile } label: {
                AvatarView(initials: viewModel.initials, tone: .navy)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")

            Text(viewModel.isNewAccount ? "Welcome, \(viewModel.firstName)" : "Hello, \(viewModel.firstName)")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)

            NotificationBell(unreadCount: viewModel.unreadCount) {
                showNotifications = true
            }
        }
        .frame(minHeight: 70)
    }

    // MARK: - Your activities

    private func activitiesSection(_ viewModel: HomeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            SectionHeader("Your activities")
            HStack(alignment: .top, spacing: 10) {
                ForEach(Module.allCases, id: \.self) { module in
                    ModuleTile(module: module, subtitle: viewModel.tileSubtitle(for: module)) {
                        selectedTab = AppTab(module)
                    }
                }
            }
        }
    }

    // MARK: - Your people

    private func peopleSection(_ viewModel: HomeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            SectionHeader("Your people", actionTitle: "See all") {
                toasts.show("Your people is coming with task A6", tone: .info)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    AddPersonFace {
                        toasts.show("Adding people is coming with task A6", tone: .info)
                    }
                    ForEach(viewModel.peoplePreview) { person in
                        PersonFace(person: person)
                    }
                }
            }
            .scrollClipDisabled() // faces run to the screen edge, like Figma
        }
    }

    // MARK: - In progress

    @ViewBuilder
    private func inProgressSection(_ viewModel: HomeViewModel) -> some View {
        let activities = viewModel.activities
        if !activities.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SectionHeader("In progress")
                VStack(spacing: 0) {
                    ForEach(Array(activities.enumerated()), id: \.element.id) { index, activity in
                        if index > 0 {
                            Divider().overlay(Color.benah.borderDefault)
                        }
                        ActivityRow(activity: activity) {
                            selectedTab = AppTab(activity.module)
                        }
                    }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s4)
                .benahCard(padding: 0)
            }
        }
    }

    // MARK: - New account (welcome)

    private func welcome(_ viewModel: HomeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Let's get you started")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("You're not part of any group yet. Start something new below, or join with a code someone shared with you.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Join with a code") {
                    toasts.show("Joining with a code is coming with task J5", tone: .info)
                }
                .buttonStyle(.benah(.secondary))
                .padding(.top, Space.s4)
            }
            .benahCard()

            VStack(alignment: .leading, spacing: Space.s12) {
                SectionHeader("Start something")
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Module.allCases, id: \.self) { module in
                        ModuleTile(module: module, subtitle: module.startSubtitle) {
                            selectedTab = AppTab(module)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Loading

    private var loading: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { _ in
                    SkeletonBlock(height: 112, cornerRadius: Radius.lg)
                }
            }
            SkeletonBlock(width: 120, height: 18)
            SkeletonBlock(height: 150, cornerRadius: Radius.lg)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

// MARK: - Helpers

extension AppTab {
    /// The tab that shows a module, e.g. `.jamiya` → the Jam'iya tab.
    init(_ module: Module) {
        switch module {
        case .jamiya: self = .jamiya
        case .lammah: self = .lammah
        case .qattah: self = .qattah
        }
    }
}

private extension Module {
    /// Subtitle on the "Start something" tiles of a new account.
    var startSubtitle: String {
        switch self {
        case .jamiya: "Save together"
        case .lammah: "Meet up"
        case .qattah: "Split a bill"
        }
    }
}

// MARK: - Previews

#Preview("Home") {
    NavigationStack {
        HomeView(selectedTab: .constant(.home))
    }
    .environment(AppSession.preview)
    .environment(ToastCenter())
}

#Preview("Home · dark") {
    NavigationStack {
        HomeView(selectedTab: .constant(.home))
    }
    .environment(AppSession.preview)
    .environment(ToastCenter())
    .preferredColorScheme(.dark)
}
