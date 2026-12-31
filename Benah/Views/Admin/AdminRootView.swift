// AdminRootView.swift
// Task X1 (Sarah Aljannusani): what a staff account sees after logging in.
//
// Staff log in on the SAME Log in screen as everyone else ("Log in with email instead").
// RootView checks the profile: role "admin" opens these tabs instead of the member tabs.
// Nobody can become an admin from the app: admin accounts are only created in the Firebase
// console (Authentication user + users/{uid} with role "admin" + admins/{uid}), and the
// rules stop a user from changing their own role.
//
//   Overview  · numbers, chart and reports that need attention   (X1)
//   Reports   · handle "Report a problem"                          (X2)
//   Accounts  · find people, restrict / unrestrict                 (X3)
//   Groups    · every Jam'iya, Lammah and Qattah, from the Overview numbers (X3)
//   Manage    · feature status, announcements, action log          (X5)
//   Profile   · name, Administrator badge, appearance, sign out    (X4)

import SwiftUI

enum AdminTab: String, CaseIterable, Identifiable {
    case overview, reports, accounts, manage, profile
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .overview: "Overview"
        case .reports: "Reports"
        case .accounts: "Accounts"
        case .manage: "Manage"
        case .profile: "Profile"
        }
    }

    /// Benah's own line icons, like the member tab bar (not the filled system ones).
    var icon: BenahIcon {
        switch self {
        case .overview: .home
        case .reports: .flag
        case .accounts: .users
        case .manage: .sliders
        case .profile: .user
        }
    }
}

extension EnvironmentValues {
    /// true for the one super admin (admins/{uid}.superAdmin): sees every admin's actions
    /// and can turn other admins off. Normal admins see only their own actions.
    @Entry var isSuperAdmin = false
}

struct AdminRootView: View {
    @Environment(AppSession.self) private var session
    /// admins/{my uid}, live: if the super admin turns this account off, it closes at once.
    @State private var staff: StaffRecord?
    @State private var selection: AdminTab = .overview
    /// Which accounts the Accounts tab shows (the Overview's "Restricted" number opens it filtered).
    @State private var accountsFilter: AccountFilter = .all
    /// Which reports the Reports tab shows (the Overview's "Needs you" card picks New or Mine).
    @State private var reportsTab: ReportTab = .new
    @State private var reportsKind: ReportKind = .all
    /// Bumped when the open tab is tapped again: that tab goes back to its first screen
    /// (same as the member tabs).
    @State private var stackIDs: [AdminTab: Int] = [:]
    /// The report a tapped banner is about, opened over whatever the admin was doing.
    @State private var tappedReport: Report?

    var body: some View {
        Group {
            if staff?.isActive == false {
                // Only for the moment before the sign-out finishes.
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                tabs
                    .sheet(item: $tappedReport) { report in
                        NavigationStack {
                            AdminReportDetailView(report: report)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button("Close") { tappedReport = nil }
                                    }
                                }
                        }
                    }
            }
        }
        .environment(\.isSuperAdmin, staff?.isSuperAdmin ?? false)
        // Every log in starts on Overview (not on the tab the last admin left open).
        .onChange(of: session.currentUser?.id, initial: true) {
            selection = .overview
            accountsFilter = .all
            reportsTab = .new
            reportsKind = .all
            stackIDs = [:]
            tappedReport = nil
            openTappedBanner()   // the tap may have opened the app, before this screen existed
        }
        .onChange(of: NotificationRouter.shared.pendingAdmin) { openTappedBanner() }
        // Banners for new reports and everything new in the bell. Starts once we know this is
        // an active admin, and stops by itself on sign out.
        .task(id: notifierID) {
            guard notifierID != nil, let me = session.currentUser?.id else { return }
            // Staff skip the members' permissions screen, so this phone may never have asked.
            await NotificationPermission.requestIfNeeded()
            await AdminNotifier(store: session.store, me: me, superAdmin: staff?.isSuperAdmin ?? false,
                                isSignedIn: { [session] in session.state == .signedIn && session.userId == me },
                                popUpsOff: { [session] in session.currentUser?.popUpsOff ?? [] }).run()
        }
        // Runs again for each admin who logs in (not only the first one on this phone).
        .task(id: session.currentUser?.id) {
            staff = nil
            guard let me = session.currentUser?.id else { return }
            // Emergency controls, for Needs you ("a pause ended…") and the Manage tab.
            FeatureFlags.shared.start(store: session.store)
            do {
                for try await saved in session.store.listen(StaffRecord.self, at: FirestorePath.admin(me)) {
                    staff = saved
                    // Deactivated while using the app: out at once, back to Log in.
                    if saved?.isActive == false {
                        await session.signOutDeactivatedAdmin()
                        return
                    }
                }
            } catch {
                staff = await AdminService.staffRecord(for: me, store: session.store)
            }
        }
    }

    /// Changes when another admin logs in, or this one becomes (or stops being) super admin.
    private var notifierID: String? {
        guard let me = session.currentUser?.id, let staff, staff.isActive else { return nil }
        return "\(me)-\(staff.isSuperAdmin)"
    }

    /// Goes where the tapped banner points, and opens the report when it's about one.
    private func openTappedBanner() {
        guard session.currentUser != nil, let link = NotificationRouter.shared.pendingAdmin else { return }
        NotificationRouter.shared.pendingAdmin = nil
        switch link.kind {
        case .newReport, .newAppeal, .newQuestion:
            reportsTab = .new
            reportsKind = link.kind == .newAppeal ? .appeals : link.kind == .newQuestion ? .questions : .reports
            selection = .reports
        case .resolved:
            reportsTab = .done
            reportsKind = .all
            selection = .reports
        case .pauseByAdmin:
            selection = .manage
        case .pauseEnded, .announcementEnded:
            selection = .overview
        }
        guard let id = link.reportId else { return }
        let me = session.currentUser?.id
        Task {
            let report = try? await session.store.get(Report.self, at: "\(FirestorePath.reports)/\(id)")
            if let report, session.currentUser?.id == me { tappedReport = report }
        }
    }

    private var tabs: some View {
        ZStack(alignment: .bottom) {
            // The system TabView keeps each tab alive; its own bar is hidden and the floating
            // Benah bar is drawn instead, exactly like MainTabView.
            TabView(selection: $selection) {
                ForEach(AdminTab.allCases) { tab in
                    NavigationStack { screen(for: tab) }
                        // Each admin screen leaves room for the floating bar itself (adminTabBarRoom).
                        .id(stackIDs[tab, default: 0])
                        .tag(tab)
                        .toolbar(.hidden, for: .tabBar)
                }
            }
            .tint(Color.benah.brandNavy)

            AdminTabBar(selection: $selection) { tab in stackIDs[tab, default: 0] += 1 }
                .padding(.bottom, Space.s4)
        }
        .ignoresSafeArea(.keyboard)
    }

    @ViewBuilder
    private func screen(for tab: AdminTab) -> some View {
        switch tab {
        case .overview:
            AdminOverviewView(selectedTab: $selection, accountsFilter: $accountsFilter, reportsTab: $reportsTab,
                              reportsKind: $reportsKind)
        case .reports:
            AdminReportsView(tab: $reportsTab, kind: $reportsKind)
        case .accounts:
            AdminAccountsView(filter: $accountsFilter)
        case .manage:
            AdminManageView()
        case .profile:
            AdminProfileView()
        }
    }
}

/// The floating glass bar, the same as BenahTabBar but with the admin's five tabs.
extension View {
    /// Space at the end of an admin screen, so the last row can scroll above the floating
    /// tab bar instead of hiding under it (like the member screens).
    func adminTabBarRoom() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 96) }
    }

    /// A main action in an admin list (Take this report, Resolve report…): a real Benah
    /// button on its own row, instead of blue text.
    func adminActionButton(_ kind: BenahButtonStyle.Kind = .primary) -> some View {
        buttonStyle(.benah(kind))
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

struct AdminTabBar: View {
    @Binding var selection: AdminTab
    var onReselect: (AdminTab) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AdminTab.allCases) { tab in
                let isActive = tab == selection
                Button {
                    if tab == selection { onReselect(tab) } else { selection = tab }
                } label: {
                    VStack(spacing: 2) {
                        BenahIconView(tab.icon, size: 22)
                        Text(tab.title).benahFont(.labelS).lineLimit(1)
                    }
                    .foregroundStyle(isActive ? Color.benah.brandNavy : Color.benah.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background {
                        if isActive { Capsule().fill(Color.benah.brandNavyTint) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.benah.bgGlass)
            }
        }
        .overlay { Capsule().strokeBorder(Color.benah.borderDefault, lineWidth: 1) }
        .elevation(.raised)
        .padding(.horizontal, Space.s16)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selection)
    }
}
