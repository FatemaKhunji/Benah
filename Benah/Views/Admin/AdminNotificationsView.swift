// AdminNotificationsView.swift
// Task X1 (Sarah Aljannusani): the bell on the Overview. What happened in the last 30 days:
// new reports and appeals, reports other admins resolved, announcements that ended by
// themselves. Tap a report line to open it. Opening this page marks everything as seen.

import SwiftUI

struct AdminNotificationsView: View {
    /// The Overview's own reports and announcements.
    let model: AdminOverviewViewModel

    @Environment(AppSession.self) private var session
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    /// When the page opened, read before it's marked as seen (for the "New" dots).
    @State private var seenBefore: Date?

    private var notices: [AdminNotice] {
        model.notices(me: session.currentUser?.id ?? "", superAdmin: isSuperAdmin)
    }

    var body: some View {
        let notices = self.notices
        List {
            Section {
                AdminHeader(overline: "Last 30 days", title: "Notifications")
                    .adminListHeaderRow()
            }
            if let error = model.reportsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            Section {
                if !model.isLoadingReports, notices.contains(where: { $0.date > (seenBefore ?? .distantPast) }) {
                    // Clears the "New" dots now, not only next time (29 Dec, Sarah).
                    HStack {
                        Spacer()
                        Button("Mark all as read") { seenBefore = .now }
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.brandNavy)
                    }
                    .listRowBackground(Color.clear)
                }
                if model.isLoadingReports {
                    AdminSkeletonRows()
                } else if notices.isEmpty, model.reportsError != nil {
                    EmptyView()   // the error above says it
                } else if notices.isEmpty {
                    Text("Nothing yet. What other admins decided, and pauses or announcements that ended, show here. New reports are in Needs you.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(notices) { notice in
                        if let id = notice.reportId, let report = model.reports.first(where: { $0.id == id }) {
                            NavigationLink { AdminReportDetailView(report: report) } label: { row(notice) }
                        } else if let module = notice.module {
                            // Another admin's pause: the super admin can make it longer here.
                            VStack(alignment: .leading, spacing: Space.s8) {
                                row(notice)
                                AdminExtendPauseMenu(module: module, isRequest: notice.asks)
                                    .padding(.leading, 52)
                            }
                        } else {
                            row(notice)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        // Room under the round back button, so the top isn't hidden behind it (30 Dec, Sarah).
        .contentMargins(.top, Space.s16, for: .scrollContent)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard let me = session.currentUser?.id else { return }
            if seenBefore == nil { seenBefore = AdminNoticesSeen.get(me) ?? .distantPast }
            AdminNoticesSeen.markSeen(me)
            AppIconBadge.set(0)   // the app icon follows the bell at once
        }
        // Opened before the Overview had its reports: opening this page stopped it, so finish
        // loading here.
        .task {
            guard model.isLoadingReports else { return }
            async let reports: Void = model.listenToReports()
            async let announcements: Void = model.listenToAnnouncements()
            _ = await (reports, announcements)
        }
        // What arrives while the page is open has been seen too.
        .onChange(of: notices.count) {
            if let me = session.currentUser?.id { AdminNoticesSeen.markSeen(me) }
        }
    }

    private func row(_ notice: AdminNotice) -> some View {
        let isNew = notice.date > (seenBefore ?? .distantPast)
        return HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint(notice.kind))
                .frame(width: 40, height: 40)
                .overlay { BenahIconView(icon(notice.kind), size: 18).foregroundStyle(color(notice.kind)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(2)
                Text(notice.detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Space.s8)
            VStack(alignment: .trailing, spacing: Space.s4) {
                Text(notice.date, format: .relative(presentation: .named))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textTertiary)
                if isNew {
                    Circle().fill(Color.benah.danger).frame(width: 8, height: 8)
                        .accessibilityLabel("New")
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func icon(_ kind: AdminNotice.Kind) -> BenahIcon {
        switch kind {
        case .newReport: .flag
        case .newAppeal: .shield
        case .newQuestion: .info
        case .resolved: .check
        case .announcementEnded: .message
        case .pauseEnded: .clock
        case .pauseByAdmin: .clock
        }
    }

    private func tint(_ kind: AdminNotice.Kind) -> Color {
        switch kind {
        case .newReport: Color.benah.dangerTint
        case .newAppeal: Color.benah.warningTint
        case .newQuestion: Color.benah.brandNavyTint
        case .resolved: Color.benah.successTint
        case .announcementEnded: Color.benah.brandNavyTint
        case .pauseEnded: Color.benah.successTint
        case .pauseByAdmin: Color.benah.warningTint
        }
    }

    private func color(_ kind: AdminNotice.Kind) -> Color {
        switch kind {
        case .newReport: Color.benah.danger
        case .newAppeal: Color.benah.warning
        case .newQuestion: Color.benah.brandNavy
        case .resolved: Color.benah.success
        case .announcementEnded: Color.benah.brandNavy
        case .pauseEnded: Color.benah.success
        case .pauseByAdmin: Color.benah.warning
        }
    }
}

/// Super admin: make a pause longer (another admin can only pause for 1 hour and may ask for
/// more). Face ID, then saved in the action log.
struct AdminExtendPauseMenu: View {
    let module: Module
    var isRequest = false
    @Environment(AppSession.self) private var session
    @State private var isWorking = false
    @State private var result: String?
    @State private var failed = false

    var body: some View {
        if let result {
            Label(result, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                .benahFont(.caption)
                .foregroundStyle(failed ? Color.benah.danger : Color.benah.success)
        } else {
            Menu {
                Section("Make it longer") {
                    Button("1 day") { Task { await extend(.day) } }
                    Button("Until I end it") { Task { await extend(.untilEnded) } }
                }
                if FeatureFlags.shared.status.pause(module)?.onlyNewAccounts == true {
                    Section("Who is stopped") {
                        Button("Everyone, new and old accounts") { Task { await widen() } }
                    }
                }
            } label: {
                Label(isRequest ? "Answer request" : "Change pause", systemImage: "slider.horizontal.3")
                    .benahFont(.labelM)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .foregroundStyle(Color.benah.warning)
                    .background(Color.benah.warningTint, in: Capsule())
            }
            .disabled(isWorking)
        }
    }

    private func widen() async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Pause \(module.displayName) for everyone") else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.pauseForEveryone(module)
            failed = false
            result = "Now paused for everyone"
        } catch {
            failed = true
            result = error.localizedDescription
        }
    }

    private func extend(_ length: PauseLength) async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Make the \(module.displayName) pause longer") else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.extendPause(module, length: length)
            failed = false
            result = length == .untilEnded ? "Paused until you end it" : "Paused for 1 more day"
        } catch {
            failed = true
            result = error.localizedDescription
        }
    }
}
