// NotificationsView.swift
// Task H2 – In-app notifications list (Fatima Alrafaei).
// Figma: "Notifications_FatimaAlrafaei_202406461", the per-module filters
// ("Notifications-Jamiya / -Lammah / -Qattah") and "Notifications-NewAccountEmpty".
//
// Opened from the bell on Home. Shows a live list from Firestore:
//   • segmented control to filter by module
//   • "Today" / "Earlier" sections, with "Mark all as read"
//   • unread notifications have a navy dot and a bold title
//   • tapping one marks it read and opens its module
//   • join requests and invitations have Decline / Approve (Accept) buttons

import SwiftUI

struct NotificationsView: View {
    /// Called after a notification is tapped, with the module it belongs to.
    var onOpenModule: (Module?) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    /// Bumped by "Try again": restarts the `.task` below, so old listeners are closed first.
    @State private var reloadToken = 0
    @State private var viewModel: NotificationsViewModel?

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
        case .empty:
            // A brand-new account has nothing at all.
            EmptyStateView(icon: .jamiya, title: "You're all caught up",
                           message: "Requests, invitations and payment updates will appear here.")
        case .loaded:
            ModuleSegmentedControl(selection: Binding(get: { viewModel.filter },
                                                      set: { viewModel.filter = $0 }))
                .padding(.horizontal, Space.s20)

            if viewModel.sections.isEmpty {
                // Nothing for this filter (e.g. no Qattah notifications yet).
                let module = viewModel.filter
                EmptyStateView(icon: module?.icon ?? .bell, module: module,
                               title: "Nothing here yet",
                               message: "\(module?.displayName ?? "New") notifications will appear here.")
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
                                showsAnswerButtons: viewModel.needsAnswer(notification),
                                onOpen: {
                                    Task {
                                        await viewModel.open(notification)
                                        onOpenModule(notification.module)
                                    }
                                },
                                onAnswer: { accept in
                                    Task {
                                        let message = await viewModel.respond(to: notification, accept: accept)
                                        toasts.show(message, tone: accept ? .success : .info)
                                    }
                                })
                        }
                    }
                    .padding(.horizontal, Space.s20)
                }
            }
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

#Preview("Notifications") {
    NavigationStack {
        NotificationsView()
    }
    .environment(AppSession.preview)
    .environment(ToastCenter())
}
