// AdminReportsView.swift
// Task X2 (Sarah Aljannusani): the Reports tab.
//
//   New · Mine · All (newest first, live), and what they're about: All · Jam'iya ·
//   Lammah · Qattah · Payment problems · Appeals · Questions. "Take this report" (or
//   "Take this question") moves one from New to Mine.
//   → a report (AdminReportDetailView): what was reported, in which group, by whom, and
//     the three outcomes: No action needed · Send a warning · Restrict the account.
//
// Reports come from Ghufran's "Report a problem" (task G2) in each group's menu.

import SwiftUI

enum ReportFilter: String, CaseIterable, Identifiable {
    case open, resolved
    var id: String { rawValue }
    var title: String { self == .open ? "Open" : "Resolved" }
}

struct AdminReportsView: View {
    @Environment(AppSession.self) private var session
    @State private var reports: [Report] = []
    @State private var isLoading = true
    @State private var error: String?
    /// New · Mine · All (the Overview's "Needs you" card can open Mine).
    @Binding var tab: ReportTab
    @State private var topic: ReportTopic = .any

    private var myId: String { session.currentUser?.id ?? "" }
    private var shown: [Report] { AdminReportsView.shown(reports, tab: tab, topic: topic, me: myId) }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "What members told us", title: "Reports")
                    .adminListHeaderRow()
            }
            Section {
                Picker("Show", selection: $tab) {
                    ForEach(ReportTab.allCases) { t in
                        Text(t == .all ? t.title
                             : "\(t.title) · \(AdminReportsView.shown(reports, tab: t, topic: .any, me: myId).count)").tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s8) {
                        ForEach(ReportTopic.allCases) { option in
                            AdminFilterChip(title: option.title, isOn: option == topic) { topic = option }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: Space.s8, leading: 0, bottom: 0, trailing: 0))
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }

            Section {
                if isLoading {
                    AdminSkeletonRows()
                } else if shown.isEmpty {
                    Text(AdminReportsView.emptyText(tab: tab, topic: topic))
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(shown) { report in
                        NavigationLink {
                            AdminReportDetailView(report: report)
                        } label: {
                            AdminReportRow(report: report, me: myId)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Reports")
        .toolbar(.hidden, for: .navigationBar)
        .task {
            do {
                for try await items in session.store.listen(Report.self, in: FirestorePath.reports) {
                    reports = items
                    isLoading = false
                    error = nil
                }
            } catch {
                self.error = "Couldn't load reports. Check the connection and open the tab again."
                isLoading = false
            }
        }
    }

    /// New: open, nobody took it. Mine: open, I took it. All: everything. Newest first.
    nonisolated static func shown(_ reports: [Report], tab: ReportTab, topic: ReportTopic, me: String) -> [Report] {
        reports
            .filter { report in
                switch tab {
                case .new: report.status == .open && report.handlerId == nil
                case .mine: report.status == .open && report.handlerId == me
                case .all: true
                }
            }
            .filter(topic.matches)
            .sorted { $0.createdAt > $1.createdAt }
    }

    nonisolated static func emptyText(tab: ReportTab, topic: ReportTopic) -> String {
        if topic != .any { return "Nothing here for \(topic.title)." }
        switch tab {
        case .new: return "No new reports. When someone uses \"Report a problem\" in a group, it shows here."
        case .mine: return "You haven't taken any reports. Open one in New and tap \"Take this report\"."
        case .all: return "No reports yet."
        }
    }

    /// Open: oldest first would bury new ones, so newest first in both lists.
    nonisolated static func filtered(_ reports: [Report], _ filter: ReportFilter) -> [Report] {
        reports
            .filter { filter == .open ? $0.status == .open : $0.status == .resolved }
            .sorted { filter == .open ? $0.createdAt > $1.createdAt
                                      : ($0.resolvedAt ?? $0.createdAt) > ($1.resolvedAt ?? $1.createdAt) }
    }
}

/// What was reported, where, and how long ago (or how it was resolved).
struct AdminReportRow: View {
    let report: Report
    var me: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(report.module?.tint ?? (report.isQuestion == true ? Color.benah.brandNavyTint : Color.benah.dangerTint))
                .frame(width: 40, height: 40)
                .overlay {
                    BenahIconView(report.module?.icon ?? (report.isQuestion == true ? BenahIcon.message : BenahIcon.flag), size: 18)
                        .foregroundStyle(report.module?.color ?? (report.isQuestion == true ? Color.benah.brandNavy : Color.benah.danger))
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(report.reason)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(2)
                Text(AdminOverviewViewModel.subtitle(for: report))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(1)
                if let outcome = report.outcome, report.status == .resolved {
                    Text((report.isAsk ? "Answered" : outcome.title) + (report.resolvedByName.map { " · by \($0)" } ?? ""))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.brandNavy)
                } else if let handler = report.handlerName {
                    Text(report.handlerId == me ? "You're handling it" : "\(handler) is handling it")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.brandNavy)
                }
            }
            Spacer(minLength: Space.s8)
            Text(report.createdAt, format: .relative(presentation: .named))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// A small round filter button (Reports: All · Jam'iya · Lammah · Qattah · Payment problems ·
/// Appeals · Questions).
struct AdminFilterChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .benahFont(.labelS)
                .padding(.horizontal, Space.s12)
                .padding(.vertical, 6)
                .foregroundStyle(isOn ? Color.white : Color.benah.textPrimary)
                .background(Capsule().fill(isOn ? Color.benah.brandNavy : Color.benah.bgSurface))
                .overlay(Capsule().strokeBorder(isOn ? Color.clear : Color.benah.borderDefault, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
