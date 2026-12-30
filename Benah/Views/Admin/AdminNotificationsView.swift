// AdminNotificationsView.swift
// Task X1 (Sarah Aljannusani): the bell on the Overview. What happened in the last 30 days:
// new reports and appeals, reports other admins resolved, announcements that ended by
// themselves. Tap a report line to open it. Opening this page marks everything as seen.

import SwiftUI

struct AdminNotificationsView: View {
    let notices: [AdminNotice]
    let reports: [Report]

    @Environment(AppSession.self) private var session
    /// When the page opened, read before it's marked as seen (for the "New" dots).
    @State private var seenBefore: Date?

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "Last 30 days", title: "Notifications")
                    .adminListHeaderRow()
            }
            Section {
                if notices.contains(where: { $0.date > (seenBefore ?? .distantPast) }) {
                    // Clears the "New" dots now, not only next time (29 Dec, Sarah).
                    HStack {
                        Spacer()
                        Button("Mark all as read") { seenBefore = .now }
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.brandNavy)
                    }
                    .listRowBackground(Color.clear)
                }
                if notices.isEmpty {
                    Text("Nothing yet. What other admins decided, and pauses or announcements that ended, show here. New reports are in Needs you.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(notices) { notice in
                        if let id = notice.reportId, let report = reports.first(where: { $0.id == id }) {
                            NavigationLink { AdminReportDetailView(report: report) } label: { row(notice) }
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard let me = session.currentUser?.id else { return }
            if seenBefore == nil { seenBefore = AdminNoticesSeen.get(me) ?? .distantPast }
            AdminNoticesSeen.markSeen(me)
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
        }
    }
}
