// HomeView.swift
// Task H1 – Home screen (Fatima Alrafaei).
// Figma: "Home_FatimaAlrafaei_202406461" and "Home-NewAccountWelcome_FatimaAlrafaei_202406461".
//
// Layout, top to bottom:
//   Header       date caption · "Welcome/Hello, <first name>" · key (join with a code) · envelope (invitations) · bell (→ Notifications, H2)
//   Your Lists   "Add" circle + the user's saved groups
//   Activity     one card per running group, most urgent first; swipe for the next, "See all" for the whole list
//   Coming up    the dates ahead from all the groups (HomeComingUp), as far as the menu beside it says
//                no dates at all: "Start something new" is there instead, so the page never ends early
// Invitations are behind the envelope too.
//
// Home shows only real data for the signed-in user. Someone who has just signed up sees
// "Nothing in progress yet" and "Start something new".
//
// 📘 Learning note: why the view gets `selectedTab`
// The cards and rows need to jump to another tab. The tab selection lives in
// MainTabView, so it hands us a `Binding` to it. Setting `selectedTab = .lammah`
// here changes the tab there.

import SwiftUI

struct HomeView: View {
    @Binding var selectedTab: AppTab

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
    /// "See all" beside Activity: every group on its own screen.
    @State private var showAllActivities = false
    /// How far ahead Coming up looks. Remembered on this phone.
    @AppStorage("comingUpRange") private var comingUpRange = ComingUpRange.twoWeeks
    @State private var showJoinWithCode = false
    /// "Start something new": the module being created, and what it made.
    @State private var creating: NewGroup?
    @State private var created: (module: Module, id: String)?
    @State private var showNewQattah = false
    @State private var chosenKind: Qattah.Kind?
    @State private var newQattahKind: Qattah.Kind?

    private enum NewGroup: Identifiable {
        case jamiya, lammah
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                if let viewModel {
                    // Administrators' announcements (Manage tab, task X5), if any are showing.
                    AnnouncementBanner()
                    if let error = viewModel.errorMessage {
                        ErrorStateView(message: error) { reloadToken += 1 }
                    } else if viewModel.isLoading {
                        loading
                    } else {
                        // Coming up decides for itself what to show when there are no dates.
                        groupsSection(viewModel)
                        activitySection(viewModel)
                        comingUpSection(viewModel)
                    }
                } else {
                    loading
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, 120) // room for the floating tab bar
            .frame(maxWidth: 700)  // stays readable on iPad
            .modifier(FitsScreenWidth())
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollsToTopOnReselect()
        .fixedTabHeader {
            if let viewModel { header(viewModel).frame(maxWidth: 660) }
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
        .navigationDestination(item: $openJamiyaId) { id in JamiyaDetailView(jamiyaId: id) }
        .navigationDestination(item: $openGroupId) { id in GroupDetailView(groupId: id) }
        .navigationDestination(item: $openLiveGroup) { group in LiveGroupView(group: group) }
        .navigationDestination(item: $openLammahId) { id in LammahDetailView(lammahId: id) }
        .navigationDestination(isPresented: $showAllGroups) { YourGroupsView() }
        .navigationDestination(isPresented: $showAllActivities) {
            if let viewModel {
                AllActivitiesView(needsYou: viewModel.needsYou, inProgress: viewModel.activities, completed: viewModel.completed) { activity in
                    showAllActivities = false
                    open(activity)
                }
            }
        }
        // Made: the Qattah tab, where the new one is listed.
        .navigationDestination(item: $newQattahKind) { kind in
            QattahSetupView(kind: kind) {
                newQattahKind = nil
                selectedTab = .qattah
            }
        }
        // It opens what was joined in its own tab.
        .sheet(isPresented: $showJoinWithCode) { JoinWithCodeFlow() }
        // The setup page opens once the sheet is gone, or the push can be lost.
        .sheet(isPresented: $showNewQattah, onDismiss: {
            newQattahKind = chosenKind
            chosenKind = nil
        }) {
            NewQattahTypeSheet { chosenKind = $0 }
        }
        .fullScreenCover(item: $creating, onDismiss: {
            if let created { open(created.module, id: created.id) }
            created = nil
        }) { group in
            switch group {
            case .jamiya: CreateJamiyaFlow { created = (.jamiya, $0) }
            case .lammah: CreateLammahFlow { created = (.lammah, $0) }
            }
        }
        .sheet(isPresented: $showNewGroup) { GroupEditorView() }
        .sheet(isPresented: $showInvitations, onDismiss: {
            openLammahId = tappedLammahId
            tappedLammahId = nil
        }) {
            if let viewModel {
                InvitationsSheet(jamiyas: viewModel.jamiyaInvitations, lammahs: viewModel.lammahInvitations,
                                 qattahs: viewModel.qattahInvitations,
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
    /// greeting, with the key (join with a code), envelope and bell as small round tinted buttons. Profile is its own tab.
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
                joinButton
                InvitationsButton(count: viewModel.invitationCount) { showInvitations = true }
                NotificationBell(unreadCount: viewModel.unreadCount, tinted: true) {
                    showNotifications = true
                }
            }
        }
    }

    /// Joins a Jam'iya, Qattah or Lammah. Creating one is in its own tab.
    private var joinButton: some View {
        Button { showJoinWithCode = true } label: {
            Image(systemName: "key")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 36, height: 36)
                .background(Color.benah.brandNavyTint, in: Circle())
                .frame(width: 44, height: 44) // bigger tap area
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.isLimited)
        .opacity(session.isLimited ? 0.4 : 1)
        .accessibilityLabel("Join with a code")
    }

    /// Restricted, or an admin paused creating in this module.
    private func cantCreate(_ module: Module) -> Bool {
        session.isLimited || FeatureFlags.shared.blocks(module, .create)
    }

    private func create(_ module: Module) {
        switch module {
        case .jamiya: creating = .jamiya
        case .lammah: creating = .lammah
        case .qattah: showNewQattah = true
        }
    }

    // MARK: - Your Groups

    private func groupsSection(_ viewModel: HomeViewModel) -> some View {
        let live = viewModel.liveGroups
        return VStack(alignment: .leading, spacing: Space.s12) {
            // "See all" opens the full list (the same screen as Profile → Your groups).
            if viewModel.savedGroups.isEmpty && live.isEmpty {
                SectionHeader("Your Lists")
            } else {
                SectionHeader("Your Lists", actionTitle: "See all") { showAllGroups = true }
            }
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

    // MARK: - Activity

    /// The first cards; the rest are under "See all".
    private static let cardLimit = 8

    private func activitySection(_ viewModel: HomeViewModel) -> some View {
        let running = viewModel.allRunning
        return VStack(alignment: .leading, spacing: Space.s12) {
            if running.isEmpty && viewModel.completed.isEmpty {
                SectionHeader("Activity")
            } else {
                SectionHeader("Activity", actionTitle: "See all") { showAllActivities = true }
            }
            if running.isEmpty {
                Text("Nothing in progress yet")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.s24)
                    .benahCard()
            } else {
                ActivityCards(items: Array(running.prefix(Self.cardLimit)), onOpen: open)
            }
        }
    }

    // MARK: - Coming up

    @ViewBuilder
    private func comingUpSection(_ viewModel: HomeViewModel) -> some View {
        let ahead = viewModel.comingUp
        let items = ahead.filter { comingUpRange.contains($0.date) }
        VStack(alignment: .leading, spacing: Space.s12) {
            if ahead.isEmpty {
                SectionHeader("Start something new")
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Module.allCases, id: \.self) { module in
                        ModuleTile(module: module, subtitle: startText(module)) { create(module) }
                            .disabled(cantCreate(module))
                            .opacity(cantCreate(module) ? 0.4 : 1)
                    }
                }
            } else {
                HStack {
                    SectionHeader("Coming up")
                    ComingUpRangeMenu(selection: $comingUpRange)
                }
                VStack(spacing: 0) {
                    if items.isEmpty, let next = ahead.first {
                        nothingInRange(next: next.date)
                    }
                    ForEach(items) { item in
                        if item.id != items.first?.id {
                            Divider().overlay(Color.benah.borderDefault)
                        }
                        ComingUpRow(item: item) { open(item.module, id: item.groupId) }
                    }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s4)
                .benahCard(padding: 0)
            }
        }
    }

    /// Dates only later than the chosen range: says when the first one is.
    private func nothingInRange(next: Date) -> some View {
        VStack(spacing: Space.s4) {
            Text("Nothing in \(comingUpRange.inSentence)")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Next date: \(next.formatted(Date.FormatStyle.dateTime.day().month(.wide).year().inBahrain))")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s16)
        .accessibilityElement(children: .combine)
    }

    private func startText(_ module: Module) -> String {
        switch module {
        case .jamiya: "Save together"
        case .qattah: "Split a bill"
        case .lammah: "Plan a day"
        }
    }

    /// Opens that exact group in its own tab (the same way a tapped notification does).
    private func open(_ activity: HomeActivity) {
        // An invitation opens the envelope sheet, where it's accepted or declined.
        if activity.id.hasPrefix("invitation-") {
            showInvitations = true
            return
        }
        open(activity.module, id: activity.groupId)
    }

    private func open(_ module: Module, id: String) {
        let router = NotificationRouter.shared
        switch module {
        case .jamiya: router.pendingJamiyaId = id
        case .lammah: router.pendingLammahId = id
        case .qattah: router.pendingQattahId = id
        }
        selectedTab = AppTab(module)
    }

    // MARK: - Loading

    private var loading: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            SkeletonBlock(width: 120, height: 18)
            SkeletonBlock(height: 90, cornerRadius: Radius.lg)
            SkeletonBlock(width: 120, height: 18)
            SkeletonBlock(height: 180, cornerRadius: Radius.lg)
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
