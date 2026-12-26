// NotificationsView.swift
// Task H2 – In-app notifications list (Fatima Alrafaei).
// Figma: "Notifications_FatimaAlrafaei_202406461", the per-module filters
// ("Notifications-Jamiya / -Lammah / -Qattah") and "Notifications-NewAccountEmpty".
//
// Opened from the bell on Home. Shows a live list from Firestore:
//   • segmented control to filter by module
//   • "Today" / "Earlier" sections, with "Mark all as read"
//   • unread notifications have a navy dot and a bold title
//   • tapping one marks it read and opens its group ON TOP of this list, so Back
//     comes back here (a Jam'iya or a Qattah); otherwise it opens the module's tab

import SwiftUI

struct NotificationsView: View {
    /// Called after a notification is tapped that has no group page to open here
    /// (e.g. Lammah, not built yet), with the module it belongs to.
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
    /// "Your account is restricted / active again" opens what it means (task X3).
    @State private var showAccountStatus = false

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
        // Pushed on top of this list, so Back returns to the notifications.
        .navigationDestination(item: $openJamiyaId) { id in JamiyaDetailView(jamiyaId: id) }
        .navigationDestination(item: $openQattahId) { id in QattahDetailView(qattahId: id, title: "Qattah") }
        .sheet(isPresented: $showAccountStatus) { AccountStatusSheet() }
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
            }
        }
        .frame(height: 52)
        .padding(.horizontal, Space.s12)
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
                                      showsMarkAll: index == 0 && viewModel.unreadCount > 0,
                                      viewModel: viewModel)
                        ForEach(section.items) { notification in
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
        let groupId = notification.groupId ?? ""
        switch notification.module {
        case .jamiya where !groupId.isEmpty:
            // A swap opens straight into Turns & swaps.
            if NotificationRouter.isSwap(notification.kind) {
                NotificationRouter.shared.pendingTurnsJamiyaId = groupId
            }
            openJamiyaId = groupId
        case .qattah where !groupId.isEmpty: openQattahId = groupId
        default: onOpenModule(notification.module)
        }
    }

    private func sectionHeader(_ title: String, showsMarkAll: Bool,
                               viewModel: NotificationsViewModel) -> some View {
        HStack {
            Text(title)
                .benahFont(.overline)
                .foregroundStyle(Color.benah.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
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
