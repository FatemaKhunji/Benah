// HomeView.swift
// Task H1 – Home screen (Fatima Alrafaei).
// Figma: "Home_FatimaAlrafaei_202406461" and "Home-NewAccountWelcome_FatimaAlrafaei_202406461".
//
// Layout, top to bottom:
//   Header           date caption · "Welcome/Hello, <first name>" · envelope (invitations) · bell (→ Notifications, H2)
//   (Join with a code lives in the Jam'iya tab's + menu)
//   Your activities  three module tiles (→ that module's tab)
//   Needs you        groups waiting for me (pay, vote, share my days), only when there are any
//   In progress      the other running groups, 5 at first, then "See all"
//   Your Lists       "Add" circle + the user's saved groups
// Invitations (Jam'iya and Lammah) are behind the envelope in the header.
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
    @State private var openLiveGroup: LammahLiveGroup?
    @State private var showAllGroups = false
    @State private var showInvitations = false
    /// A Lammah tapped in Invitations: kept until the sheet has closed, then opened.
    @State private var tappedLammahId: String?
    @State private var openLammahId: String?
    /// "See all" under In progress / Completed: that list on its own screen.
    @State private var showAllActivities = false
    @State private var showAllCompleted = false
    @State private var showAllNeedsYou = false
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                if let viewModel {
                    header(viewModel)
                    // An administrator's announcement (Manage tab, task X5), if one is showing.
                    AnnouncementBanner()
                    if let error = viewModel.errorMessage {
                        ErrorStateView(message: error) { reloadToken += 1 }
                    } else if viewModel.isLoading {
                        loading
                    } else {
                        // Each section decides for itself whether it has anything to show.
                        activitiesSection(viewModel)
                        groupsSection(viewModel)
                        needsYouSection(viewModel)
                        inProgressSection(viewModel)
                        completedSection(viewModel)
                    }
                } else {
                    loading
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s4)
            .padding(.bottom, 120) // room for the floating tab bar
            .frame(maxWidth: 700)  // stays readable on iPad
            .modifier(FitsScreenWidth())
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .scrollPosition($scrollPosition)
        .onChange(of: popToRoot) {
            let somethingOpen = showNotifications || openJamiyaId != nil || openGroupId != nil || openLiveGroup != nil || showAllGroups
                || showAllActivities || showAllCompleted || showAllNeedsYou || openLammahId != nil
            if somethingOpen {
                // Clearing what's open pops it with the normal slide to the right.
                showNotifications = false
                openJamiyaId = nil
                openGroupId = nil
                openLiveGroup = nil
                openLammahId = nil
                showAllGroups = false
                showAllActivities = false
                showAllCompleted = false
                showAllNeedsYou = false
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
        .navigationDestination(item: $openLiveGroup) { group in LiveGroupView(group: group) }
        .navigationDestination(item: $openLammahId) { id in LammahDetailView(lammahId: id) }
        .navigationDestination(isPresented: $showAllGroups) { YourGroupsView() }
        .navigationDestination(isPresented: $showAllActivities) {
            if let viewModel {
                AllActivitiesView(title: "In progress", items: viewModel.allRunning) { activity in
                    showAllActivities = false
                    open(activity)
                }
            }
        }
        .navigationDestination(isPresented: $showAllNeedsYou) {
            if let viewModel {
                AllActivitiesView(title: "Needs you", items: viewModel.needsYou) { activity in
                    showAllNeedsYou = false
                    open(activity)
                }
            }
        }
        .navigationDestination(isPresented: $showAllCompleted) {
            if let viewModel {
                AllActivitiesView(title: "Completed", items: viewModel.completed) { activity in
                    showAllCompleted = false
                    open(activity)
                }
            }
        }
        .sheet(isPresented: $showNewGroup) { GroupEditorView() }
        .sheet(isPresented: $showInvitations, onDismiss: {
            openLammahId = tappedLammahId
            tappedLammahId = nil
        }) {
            if let viewModel {
                InvitationsSheet(jamiyas: viewModel.jamiyaInvitations, lammahs: viewModel.lammahInvitations,
                                 onOpenLammah: { id in
                                     tappedLammahId = id
                                     showInvitations = false
                                 }) {
                    MemberNames.shared.name($0)
                }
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

    /// Same as the module tabs' header: a small coloured caption (today's date) above a big
    /// greeting, with the envelope and bell as small round tinted buttons. Profile is its own tab.
    private func header(_ viewModel: HomeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(Date.now.formatted(Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).inBahrain))
                .benahFont(.overline)
                .foregroundStyle(Color.benah.brandNavy)
            HStack(alignment: .center) {
                Text(viewModel.isNewAccount ? "Welcome, \(viewModel.firstName)" : "Hello, \(viewModel.firstName)")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                InvitationsButton(count: viewModel.invitationCount) { showInvitations = true }
                NotificationBell(unreadCount: viewModel.unreadCount, tinted: true) {
                    showNotifications = true
                }
            }
        }
        .padding(.top, Space.s12)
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
        let live = viewModel.liveGroups
        return VStack(alignment: .leading, spacing: Space.s12) {
            // "View all" opens the full list (the same screen as Profile → Your groups).
            if viewModel.savedGroups.isEmpty && live.isEmpty {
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
                    // Live groups from my Lammahs come first: they don't stay for long.
                    ForEach(live) { group in
                        Button { openLiveGroup = group } label: {
                            LiveGroupFace(group: group)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the live group")
                    }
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

    // MARK: - Needs you

    /// Only when something waits for me. At most 3 rows, then "See all".
    @ViewBuilder
    private func needsYouSection(_ viewModel: HomeViewModel) -> some View {
        let items = Array(viewModel.needsYou.prefix(3))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                if viewModel.needsYou.count > 3 {
                    SectionHeader("Needs you", actionTitle: "See all") { showAllNeedsYou = true }
                } else {
                    SectionHeader("Needs you")
                }
                rowsCard(items)
            }
        }
    }

    // MARK: - In progress

    private func inProgressSection(_ viewModel: HomeViewModel) -> some View {
        // Anything past the first 3 "Needs you" rows is listed here too, so nothing is hidden.
        let activities = Array(viewModel.needsYou.dropFirst(3)) + viewModel.activities
        return VStack(alignment: .leading, spacing: Space.s12) {
            // "See all" opens the whole list on its own screen (like Your Lists → View all).
            SectionHeader("In progress", actionTitle: "See all") { showAllActivities = true }
            if activities.isEmpty {
                // Always shown; empty until the user creates or joins something.
                Text(viewModel.needsYou.isEmpty ? "Nothing in progress yet" : "Nothing else in progress")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.s12)
            } else {
                rowsCard(Array(activities.prefix(5)))
            }
        }
    }

    // MARK: - Completed

    /// Only when something has finished: the 3 newest, then "See all".
    @ViewBuilder
    private func completedSection(_ viewModel: HomeViewModel) -> some View {
        let items = viewModel.completed
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                if items.count > 3 {
                    SectionHeader("Completed", actionTitle: "See all") { showAllCompleted = true }
                } else {
                    SectionHeader("Completed")
                }
                rowsCard(Array(items.prefix(3)))
            }
        }
    }

    private func rowsCard(_ items: [HomeActivity]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, activity in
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

    /// Opens that exact group in its own tab (the same way a tapped notification does).
    private func open(_ activity: HomeActivity) {
        // An invitation opens the envelope sheet, where it's accepted or declined.
        if activity.id.hasPrefix("invitation-") {
            showAllNeedsYou = false
            showInvitations = true
            return
        }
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

// MARK: - See all

/// One whole list (In progress or Completed), from that section's "See all".
private struct AllActivitiesView: View {
    let title: String
    let items: [HomeActivity]
    let onOpen: (HomeActivity) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if items.isEmpty {
                    Text("Nothing here yet")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Space.s24)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, activity in
                            if index > 0 { Divider().overlay(Color.benah.borderDefault) }
                            ActivityRow(activity: activity) { onOpen(activity) }
                        }
                    }
                    .padding(.horizontal, Space.s16)
                    .padding(.vertical, Space.s4)
                    .benahCard(padding: 0)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, 120)
        }
        .benahScreenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .hidesBenahTabBar()
    }
}

/// iPhone: pins the content to the screen width so it can never be dragged sideways.
/// iPad: takes the room next to the sidebar (the "container" there is the whole screen,
/// so pinning to it pushed the cards under the sidebar and off the right edge).
private struct FitsScreenWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content.frame(maxWidth: .infinity)
        } else {
            content.containerRelativeFrame(.horizontal)
        }
    }
}
