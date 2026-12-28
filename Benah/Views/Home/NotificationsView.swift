// NotificationsView.swift
// Task H2 – In-app notifications list (Fatima Alrafaei).
// Figma: "Notifications_FatimaAlrafaei_202406461", the per-module filters
// ("Notifications-Jamiya / -Lammah / -Qattah") and "Notifications-NewAccountEmpty".
//
// Opened from the bell on Home. Shows a live list from Firestore:
//   • segmented control to filter by module
//   • "Today" / "Earlier" sections, with "Mark all as read"
//   • unread notifications have a navy dot and a bold title
//   • the bin button: pick notifications to delete, or delete all of them (asks first)
//   • tapping one marks it read and opens its group ON TOP of this list, so Back
//     comes back here (a Jam'iya, Lammah or Qattah); otherwise it opens the module's tab
//   • a Lammah reminder that no longer needs anything (already done, Lammah deleted)
//     says so in a pop-up instead

import SwiftUI

struct NotificationsView: View {
    /// Called after a notification is tapped that has no group page to open here,
    /// with the module it belongs to.
    var onOpenModule: (Module?) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    /// Bumped by "Try again": restarts the `.task` below, so old listeners are closed first.
    @State private var reloadToken = 0
    @State private var viewModel: NotificationsViewModel?
    /// The group opened from a tapped notification, shown on top of this list.
    @State private var openJamiyaId: String?
    @State private var openQattahId: String?
    @State private var openLammahId: String?
    /// Why a tapped Lammah notification has nothing left to do.
    @State private var lammahNotice: LammahNotice?

    private struct LammahNotice {
        let title: String
        let message: String
        /// Set when the Lammah can still be opened.
        let viewId: String?
    }
    /// "Your account is restricted / active again" opens what it means (task X3).
    @State private var showAccountStatus = false
    /// A message from the Benah team (a report's outcome, a warning) opens in full here,
    /// instead of jumping to the group.
    @State private var adminMessage: AppNotification?
    @Environment(TabBarVisibility.self) private var tabBar: TabBarVisibility?
    /// Picking notifications to delete.
    @State private var isSelecting = false
    @State private var selectedIds: Set<String> = []
    /// What the "are you sure?" pop-up is about to delete.
    @State private var idsToDelete: Set<String> = []
    @State private var confirmDelete = false
    @State private var isDeleting = false

    var body: some View {
        VStack(spacing: 0) {
            navBar
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s20) {
                    if let viewModel {
                        content(viewModel)
                    } else {
                        SkeletonList(rows: 4)
                    }
                }
                .padding(.top, Space.s8)
                .padding(.bottom, 120) // room for the floating tab bar
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if isSelecting { deleteBar }
        }
        .alert(idsToDelete.count == 1 ? "Delete this notification?" : "Delete \(idsToDelete.count) notifications?",
               isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        // Another tab shows other notifications, so nothing hidden stays selected.
        .onChange(of: viewModel?.filter) { selectedIds = [] }
        .onChange(of: visibleIds.isEmpty) { _, isEmpty in if isEmpty { stopSelecting() } }
        // Pushed on top of this list, so Back returns to the notifications.
        .navigationDestination(item: $openJamiyaId) { id in JamiyaDetailView(jamiyaId: id) }
        .navigationDestination(item: $openQattahId) { id in QattahDetailView(qattahId: id, title: "Qattah") }
        .navigationDestination(item: $openLammahId) { id in LammahDetailView(lammahId: id) }
        .alert(lammahNotice?.title ?? "",
               isPresented: Binding(get: { lammahNotice != nil }, set: { if !$0 { lammahNotice = nil } }),
               presenting: lammahNotice) { notice in
            if let id = notice.viewId {
                Button("View Lammah") { openLammahId = id }
            }
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
        .sheet(isPresented: $showAccountStatus) { AccountStatusSheet() }
        .sheet(item: $adminMessage) { AdminMessageSheet(notification: $0) }
        // Back from a group page: nothing above this list hides the tab bar any more, so
        // make sure it shows again (the group's count could be left behind).
        .onAppear { if !isSelecting { tabBar?.hidingScreens = 0 } }
        .trackScreen("Notifications")
        .task(id: "\(session.userId ?? "")#\(reloadToken)") {
            // Keep the same view model when coming back to this screen (no skeleton flash).
            let model = viewModel ?? NotificationsViewModel(session: session)
            viewModel = model
            await model.start()
        }
    }

    // MARK: - Nav bar (Figma: round back button + centred title)

    private var navBar: some View {
        ZStack {
            Text("Notifications")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button { dismiss() } label: {
                    BenahIconView(.back, size: 20)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSurface, in: Circle())
                        .elevation(.card)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                if isSelecting {
                    Button("Cancel") { stopSelecting() }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(isDeleting)
                } else if !visibleIds.isEmpty {
                    deleteMenu
                }
            }
        }
        .frame(height: 52)
        .padding(.horizontal, Space.s12)
    }

    // MARK: - Deleting

    /// The notifications on screen (the current tab).
    private var visibleIds: Set<String> { Set(viewModel?.filtered.map(\.id) ?? []) }

    private var deleteMenu: some View {
        Menu {
            Button("Select notifications") { isSelecting = true }
            Button(viewModel?.filter.map { "Delete all \($0.displayName)" } ?? "Delete all", role: .destructive) {
                ask(toDelete: visibleIds)
            }
        } label: {
            BenahIconView(.trash, size: 20)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(width: 44, height: 44)
                .background(Color.benah.bgSurface, in: Circle())
                .elevation(.card)
        }
        .accessibilityLabel("Delete notifications")
    }

    private var deleteBar: some View {
        let count = selectedIds.intersection(visibleIds).count
        return BottomActionBar {
            Button {
                ask(toDelete: selectedIds.intersection(visibleIds))
            } label: {
                if isDeleting { ProgressView() }
                else { Text(count == 0 ? "Select notifications to delete" : "Delete (\(count))") }
            }
            .buttonStyle(.benah(.destructive))
            .disabled(count == 0 || isDeleting)
        }
        // The bar takes the tab bar's place while selecting.
        .hidesBenahTabBar()
    }

    private func selectableRow(_ notification: AppNotification, detail: String) -> some View {
        let isSelected = selectedIds.contains(notification.id)
        return HStack(spacing: Space.s8) {
            CheckboxView(isChecked: .constant(isSelected))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            NotificationRow(notification: notification, detail: detail, showsChevron: false) {
                if isSelected { selectedIds.remove(notification.id) }
                else { selectedIds.insert(notification.id) }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private func ask(toDelete ids: Set<String>) {
        guard !ids.isEmpty else { return }
        idsToDelete = ids
        confirmDelete = true
    }

    private func stopSelecting() {
        isSelecting = false
        selectedIds = []
    }

    private func delete() async {
        guard let viewModel else { return }
        let count = idsToDelete.count
        isDeleting = true
        defer { isDeleting = false }
        if await viewModel.delete(idsToDelete) {
            stopSelecting()
            toasts.show(count == 1 ? "Notification deleted" : "\(count) notifications deleted", tone: .success)
        } else {
            toasts.show("Couldn't delete. Check your connection and try again.", tone: .danger)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ viewModel: NotificationsViewModel) -> some View {
        switch viewModel.state {
        case .loading:
            SkeletonList(rows: 4)
        case .failed(let message):
            ErrorStateView(message: message) { reloadToken += 1 }
        case .empty, .loaded:
            // The filter is always there, even before the first notification arrives.
            ModuleSegmentedControl(selection: Binding(get: { viewModel.filter },
                                                      set: { viewModel.filter = $0 }))
                .padding(.horizontal, Space.s20)

            if viewModel.sections.isEmpty {
                // Nothing yet (new account), or nothing for this filter.
                let module = viewModel.filter
                EmptyStateView(icon: module?.icon ?? .bell, module: module,
                               title: "No notifications yet",
                               message: module == nil
                                   ? "Join requests and updates from your groups will appear here."
                                   : "\(module!.displayName) updates will appear here.")
            } else {
                ForEach(Array(viewModel.sections.enumerated()), id: \.element.id) { index, section in
                    VStack(alignment: .leading, spacing: Space.s8) {
                        sectionHeader(section.title,
                                      showsMarkAll: index == 0 && !isSelecting && viewModel.unreadCount > 0,
                                      showsSelectAll: index == 0 && isSelecting,
                                      viewModel: viewModel)
                        ForEach(section.items) { notification in
                            if isSelecting {
                                selectableRow(notification, detail: viewModel.detailLine(for: notification))
                            } else {
                                NotificationRow(
                                    notification: notification,
                                    detail: viewModel.detailLine(for: notification),
                                    onOpen: {
                                        Task {
                                            await viewModel.open(notification)
                                            open(notification)
                                        }
                                    })
                            }
                        }
                    }
                    .padding(.horizontal, Space.s20)
                }
            }
        }
    }

    /// A Jam'iya or Qattah opens here (Back comes back to this list); a Jam'iya invitation
    /// shows Accept / Decline on its page. Anything else opens its module's tab.
    private func open(_ notification: AppNotification) {
        if notification.referenceId == "question" || notification.title == "Benah Team replied" {
            NotificationRouter.shared.pendingQuestions = true
            return
        }
        if notification.kind == .accountLimited || notification.kind == .accountRestored {
            showAccountStatus = true
            return
        }
        if AdminService.isBenahTeamMessage(notification) {
            adminMessage = notification
            return
        }
        let groupId = notification.groupId ?? ""
        switch notification.module {
        case .jamiya where !groupId.isEmpty:
            // A swap opens straight into Turns & swaps.
            if NotificationRouter.isSwap(notification.kind) {
                NotificationRouter.shared.pendingTurnsJamiyaId = groupId
            }
            if notification.referenceId == JamiyaService.moneyOwedReference {
                NotificationRouter.shared.pendingMoneyOwedJamiyaId = groupId
            }
            NotificationRouter.shared.rememberPayment(notification.referenceId, in: groupId)
            openJamiyaId = groupId
        case .qattah where !groupId.isEmpty: openQattahId = groupId
        case .lammah where !groupId.isEmpty: Task { await openLammah(notification) }
        default: onOpenModule(notification.module)
        }
    }

    private func openLammah(_ notification: AppNotification) async {
        guard let me = session.currentUser, let id = notification.groupId else { return }
        do {
            let (result, title) = try await LammahService(store: session.store, me: me).check(notification)
            if let text = result.message(title: title) {
                lammahNotice = LammahNotice(title: text.title, message: text.message,
                                            viewId: result.canView ? id : nil)
            } else {
                openLammahId = id
            }
        } catch {
            toasts.show("That Lammah couldn't be opened. Check your connection and try again.", tone: .danger)
        }
    }

    private func sectionHeader(_ title: String, showsMarkAll: Bool, showsSelectAll: Bool,
                               viewModel: NotificationsViewModel) -> some View {
        HStack {
            Text(title)
                .benahFont(.overline)
                .foregroundStyle(Color.benah.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if showsSelectAll {
                let allSelected = visibleIds.isSubset(of: selectedIds)
                Button(allSelected ? "Deselect all" : "Select all") {
                    selectedIds = allSelected ? [] : visibleIds
                }
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.brandNavy)
            }
            if showsMarkAll {
                Button("Mark all as read") {
                    Task {
                        if await viewModel.markAllRead() {
                            toasts.show("All caught up", tone: .success)
                        } else {
                            toasts.show("Couldn't mark them as read", tone: .danger)
                        }
                    }
                }
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.brandNavy)
            }
        }
    }
}

/// A message from the Benah team, shown in full: what was decided about a report, a
/// warning, or an appeal's decision (with the bank and 992 advice when it applies).
private struct AdminMessageSheet: View {
    let notification: AppNotification
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Label("From the Benah team", systemImage: "checkmark.shield")
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                    Text(notification.title)
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(notification.body)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(notification.createdAt.formatted(.dateTime.day().month(.wide).hour().minute()))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .padding(Space.s20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .benahScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
