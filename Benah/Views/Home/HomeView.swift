// HomeView.swift
// Task H1 – Home screen (Fatima Alrafaei).
// Figma: "Home_FatimaAlrafaei_202406461" and "Home-NewAccountWelcome_FatimaAlrafaei_202406461".
//
// Layout, top to bottom:
//   Header           avatar (→ Profile tab) · "Welcome/Hello, <first name>" · bell (→ Notifications, H2)
//   (Join with a code lives in the Jam'iya tab's + menu)
//   Your activities  three module tiles (→ that module's tab)
//   Your Groups      "Add" circle + the user's saved groups
//   In progress      a row per running Jam'iya / Lammah / Qattah ("Nothing in progress yet" when none)
//
// Home shows only real data for the signed-in user. Someone who has just signed up has
// nothing yet: the tiles say "Start new" and In progress says "Nothing in progress yet".
// Rows fill in by themselves as the user creates or joins groups.
//
// 📘 Learning note: why the view gets `selectedTab`
// The tiles and rows need to jump to another tab. The tab selection lives in
// MainTabView, so it hands us a `Binding` to it. Setting `selectedTab = .lammah`
// here changes the tab there.

import SwiftUI

struct HomeView: View {
    @Binding var selectedTab: AppTab
    /// Goes up by one each time the Home tab is tapped while Home is open (MainTabView).
    /// Something opened from Home slides back to Home, like pressing Back; on Home itself
    /// the page scrolls back to the top.
    var popToRoot: Int = 0

    @Environment(AppSession.self) private var session
    /// Bumped by "Try again": restarts the `.task` below, so old listeners are closed first.
    @State private var reloadToken = 0
    @State private var viewModel: HomeViewModel?
    @State private var showNotifications = false
    /// An invitation tapped on Home: opens that Jam'iya to accept or decline.
    @State private var openJamiyaId: String?
    /// Your Groups (task H5): "Add" opens the new-group sheet, a group circle opens that group.
    @State private var showNewGroup = false
    @State private var openGroupId: String?
    @State private var showAllGroups = false
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                if let viewModel {
                    header(viewModel)
                    if let error = viewModel.errorMessage {
                        ErrorStateView(message: error) { reloadToken += 1 }
                    } else if viewModel.isLoading {
                        loading
                    } else {
                        // Each section decides for itself whether it has anything to show.
                        activitiesSection(viewModel)
                        groupsSection(viewModel)
                        invitationsSection(viewModel)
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
            // Pin the content to the screen width so it can never be dragged sideways.
            .containerRelativeFrame(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .scrollPosition($scrollPosition)
        .onChange(of: popToRoot) {
            let somethingOpen = showNotifications || openJamiyaId != nil || openGroupId != nil || showAllGroups
            if somethingOpen {
                // Clearing what's open pops it with the normal slide to the right.
                showNotifications = false
                openJamiyaId = nil
                openGroupId = nil
                showAllGroups = false
            } else {
                withAnimation { scrollPosition.scrollTo(edge: .top) }
            }
        }
        .navigationDestination(isPresented: $showNotifications) {
            NotificationsView { module in
                // Tapping a notification opens its module's tab.
                showNotifications = false
                if let module { selectedTab = AppTab(module) }
            }
        }
        .navigationDestination(item: $openJamiyaId) { id in JamiyaDetailView(jamiyaId: id) }
        .navigationDestination(item: $openGroupId) { id in GroupDetailView(groupId: id) }
        .navigationDestination(isPresented: $showAllGroups) { YourGroupsView() }
        .sheet(isPresented: $showNewGroup) { GroupEditorView() }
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

    // MARK: - Your Groups

    private func groupsSection(_ viewModel: HomeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            // "View all" opens the full list (the same screen as Profile → Your groups).
            if viewModel.savedGroups.isEmpty {
                SectionHeader("Your Lists")
            } else {
                SectionHeader("Your Lists", actionTitle: "View all") { showAllGroups = true }
            }
            // So "Lists" doesn't read like a to-do list.
            Text("People you invite together")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .padding(.top, -Space.s8)
            // Figma: the "Add" circle first, then one circle per saved group.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    AddFace { showNewGroup = true }
                    ForEach(viewModel.savedGroups) { group in
                        Button { openGroupId = group.id } label: {
                            SavedGroupFace(group: group)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the list")
                    }
                }
            }
            .scrollClipDisabled() // faces run to the screen edge, like Figma
            .scrollBounceBehavior(.basedOnSize) // no wobble when the faces fit
        }
    }

    // MARK: - Invitations

    /// Only when there are pending invitations. Same rows and card as In progress.
    @ViewBuilder
    private func invitationsSection(_ viewModel: HomeViewModel) -> some View {
        let invitations = viewModel.invitations
        if !invitations.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SectionHeader("Invitations")
                VStack(spacing: 0) {
                    ForEach(Array(invitations.enumerated()), id: \.element.id) { index, invitation in
                        if index > 0 {
                            Divider().overlay(Color.benah.borderDefault)
                        }
                        ActivityRow(activity: invitation) { openJamiyaId = invitation.jamiyaId }
                            .accessibilityHint("Opens the invitation to accept or decline")
                    }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s4)
                .benahCard(padding: 0)
            }
        }
    }

    // MARK: - In progress

    private func inProgressSection(_ viewModel: HomeViewModel) -> some View {
        let activities = viewModel.activities
        return VStack(alignment: .leading, spacing: Space.s12) {
            SectionHeader("In progress")
            if activities.isEmpty {
                // Always shown; empty until the user creates or joins something.
                Text("Nothing in progress yet")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.s12)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(activities.enumerated()), id: \.element.id) { index, activity in
                        if index > 0 {
                            Divider().overlay(Color.benah.borderDefault)
                        }
                        ActivityRow(activity: activity) { open(activity) }
                    }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s4)
                .benahCard(padding: 0)
            }
        }
    }

    /// Opens that exact group in its own tab (the same way a tapped notification does).
    private func open(_ activity: HomeActivity) {
        let router = NotificationRouter.shared
        switch activity.module {
        case .jamiya: router.pendingJamiyaId = activity.groupId
        case .lammah: router.pendingLammahId = activity.groupId
        case .qattah: router.pendingQattahId = activity.groupId
        }
        selectedTab = AppTab(activity.module)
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
