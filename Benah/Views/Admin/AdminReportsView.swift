// AdminReportsView.swift
// Task X2 (Sarah Aljannusani): the Reports tab.
//
//   On top, what members sent: Reports · Appeals · Questions (each with how many are
//   waiting). Then New · Mine · Done. Under Reports only, what they're about: All ·
//   Jam'iya · Lammah · Qattah · Payment problems. "Take this…" moves one from New to Mine.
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
    /// Reports already checked for a deleted group (once each while the tab is open).
    @State private var checkedForDeletedGroup: Set<String> = []
    @State private var reports: [Report] = []
    @State private var isLoading = true
    @State private var error: String?
    /// New · Mine · All (the Overview's "Needs you" card can open Mine).
    @Binding var tab: ReportTab
    /// Reports · Appeals · Questions (Needs you can open Appeals or Questions).
    @Binding var kind: ReportKind
    @State private var topic: ReportTopic = .any
    /// The 🔍 next to the title opens a search (29 Dec, Sarah): handy in Done, which keeps growing.
    @State private var isSearching = false
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    private var myId: String { session.currentUser?.id ?? "" }
    private var shown: [Report] {
        let list = AdminReportsView.shown(reports, tab: tab, topic: topic, me: myId, kind: kind)
        let words = search.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return list }
        return list.filter { r in
            [r.reason, r.details, r.reporterName, r.groupName ?? "", r.aboutName ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(words) }
        }
    }

    /// "Appeals · 2": how many of that kind nobody has taken yet.
    private func kindTitle(_ k: ReportKind) -> String {
        let waiting = AdminReportsView.shown(reports, tab: .new, topic: .any, me: myId, kind: k).count
        return waiting > 0 ? "\(k.title) · \(waiting)" : k.title
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .bottom) {
                    AdminHeader(overline: "What members told us", title: "Reports")
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { isSearching.toggle() }
                        if isSearching { searchFocused = true } else { search = "" }
                    } label: {
                        Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.benah.textPrimary)
                            .frame(width: 44, height: 44)
                            .background(Color.benah.bgSurface, in: Circle())
                            .overlay { Circle().strokeBorder(Color.benah.borderDefault, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSearching ? "Close search" : "Search reports")
                }
                .adminListHeaderRow()
                .listRowSeparator(.hidden)
                if isSearching {
                    AdminSearchField(text: $search, prompt: "Group, member or reason")
                        .focused($searchFocused)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: Space.s12, leading: 2, bottom: 0, trailing: 2))
                        .listRowSeparator(.hidden)
                }
            }
            Section {
                // What members sent: problems, appeals or questions.
                Picker("Kind", selection: $kind) {
                    ForEach(ReportKind.allCases) { k in Text(kindTitle(k)).tag(k) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2))
                .listRowSeparator(.hidden)
                // Whose and how far: New · Mine · Done.
                Picker("Show", selection: $tab) {
                    ForEach(ReportTab.shownTabs) { t in
                        Text(t == .done || isLoading ? t.title
                             : "\(t.title) · \(AdminReportsView.shown(reports, tab: t, topic: .any, me: myId, kind: kind).count)").tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: Space.s8, leading: 2, bottom: 0, trailing: 2))
                .listRowSeparator(.hidden)
                if !kind.topics.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s8) {
                            ForEach(kind.topics) { option in
                                AdminFilterChip(title: option.title, isOn: option == topic) { topic = option }
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Space.s8, leading: 2, bottom: 0, trailing: 2))
                    .listRowSeparator(.hidden)
                }
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }

            Section {
                if isLoading {
                    AdminSkeletonRows(count: 6)
                } else if reports.isEmpty, error != nil {
                    EmptyView()   // the error above says it
                } else if shown.isEmpty {
                    Text(search.trimmingCharacters(in: .whitespaces).isEmpty
                         ? AdminReportsView.emptyText(tab: tab, topic: topic, kind: kind)
                         : "Nothing here matches \u{201C}\(search)\u{201D}. Try New, Mine or Done.")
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
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("Reports")
        // The chips are only for problem reports: start again from "All" on another kind.
        .onChange(of: kind) { topic = .any }
        // "All" isn't a tab any more (it's Done now).
        .onAppear { if tab == .all { tab = .done } }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            do {
                for try await items in session.store.listen(Report.self, in: FirestorePath.reports) {
                    reports = items
                    isLoading = false
                    error = nil
                    await closeReportsOfDeletedGroups(items)
                }
            } catch {
                self.error = "Couldn't load reports. Check the connection and open the tab again."
                isLoading = false
            }
        }
    }

    /// Reports whose group was deleted (by its host) and that aren't about a person close by
    /// themselves, so admins never see something they can't act on. Each is checked once.
    private func closeReportsOfDeletedGroups(_ items: [Report]) async {
        guard let service = session.adminService else { return }
        for report in items where report.status == .open && report.groupId != nil
                                  && !checkedForDeletedGroup.contains(report.id) {
            checkedForDeletedGroup.insert(report.id)
            _ = await service.closeIfGroupGone(report)
        }
    }

    /// New: open, nobody took it. Mine: open, I took it. All: everything. Newest first.
    /// `kind`: nil means every kind (reports, appeals and questions together).
    nonisolated static func shown(_ reports: [Report], tab: ReportTab, topic: ReportTopic, me: String,
                                  kind: ReportKind? = nil) -> [Report] {
        reports
            .filter { report in
                switch tab {
                case .new: report.status == .open && report.handlerId == nil
                case .mine: report.status == .open && report.handlerId == me
                case .all: true
                case .done: report.status == .resolved
                }
            }
            .filter(topic.matches)
            .filter { kind?.matches($0) ?? true }
            .sorted { tab == .done ? ($0.resolvedAt ?? $0.createdAt) > ($1.resolvedAt ?? $1.createdAt)
                                   : $0.createdAt > $1.createdAt }
    }

    nonisolated static func emptyText(tab: ReportTab, topic: ReportTopic, kind: ReportKind = .reports) -> String {
        if topic != .any { return "Nothing here for \(topic.title)." }
        let noun = kind == .all ? "reports, appeals or questions" : kind == .reports ? "reports" : kind == .appeals ? "appeals" : "questions"
        switch tab {
        case .new:
            switch kind {
            case .all: return "Nothing new. Reports, appeals and questions from members show here."
            case .reports: return "No new reports. When someone uses \"Report a problem\" in a group, it shows here."
            case .appeals: return "No new appeals. A restricted member can make one from their account page."
            case .questions: return "No new questions. Members ask from Profile → Q&A."
            }
        case .mine: return "You haven't taken any \(noun). Open one in New and tap \"Take this\"."
        case .all, .done: return "No \(noun) done yet."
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
                .fill(report.module?.homeTint ?? (report.isQuestion == true ? Color.benah.brandNavyTint : Color.benah.dangerTint))
                .frame(width: 40, height: 40)
                .overlay {
                    BenahIconView(report.module?.icon ?? (report.isQuestion == true ? BenahIcon.message : BenahIcon.flag), size: 18)
                        .foregroundStyle(report.module?.homeText ?? (report.isQuestion == true ? Color.benah.brandNavy : Color.benah.danger))
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(report.reason)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(2)
                Text(AdminOverviewViewModel.subtitle(for: report))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(2)
                // Who sent it, on its own line (29 Dec, Sarah): "About" and "From" never mix up.
                if report.aboutName?.isEmpty == false || report.groupName?.isEmpty == false {
                    Text("From \(report.reporterName)")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textTertiary)
                        .lineLimit(1)
                }
                if let outcome = report.outcome, report.status == .resolved {
                    Text((report.isAsk ? "Answered" : report.outcomeTitle ?? outcome.title) + (report.resolvedByName.map { " · by \($0)" } ?? ""))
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
