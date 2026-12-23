// AdminOverviewView.swift
// Task X1 (Sarah Aljannusani): the administrator's dashboard.
//
//   ┌ "Administrator" + Hello, name
//   ├ Needs attention: how many reports are open → opens the Reports tab
//   ├ Numbers: people, restricted, Jam'iyas running / waiting, Lammahs, Qattahs
//   │   (tap one: People / Restricted open Accounts, the groups open the Groups list)
//   ├ Last 5 weeks: reports and new members per week (Swift Charts)
//   └ Newest open reports (up to 5)
//
// Pull down to refresh the numbers; reports update by themselves.

import SwiftUI
import Charts

struct AdminOverviewView: View {
    @Binding var selectedTab: AdminTab
    @Binding var accountsFilter: AccountFilter
    @Environment(AppSession.self) private var session
    @State private var model: AdminOverviewViewModel?

    private let columns = [GridItem(.flexible(), spacing: Space.s12),
                           GridItem(.flexible(), spacing: Space.s12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                greeting
                attentionCard
                numbers
                trends
                newestReports
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s32)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Overview")
        .toolbar(.hidden, for: .navigationBar)   // the greeting is the header, like the member tabs
        .refreshable { await model?.loadCounts() }
        .task {
            let model = AdminOverviewViewModel(store: session.store)
            self.model = model
            async let numbers: Void = model.loadCounts()
            async let reports: Void = model.listenToReports()
            _ = await (numbers, reports)
        }
    }

    // MARK: Greeting

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 4) {
            AdminHeader(overline: "Administrator", title: "Hello, \(session.currentUser?.firstName ?? "there")")
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Needs attention

    private var attentionCard: some View {
        let open = model?.openCount ?? 0
        let loading = model?.isLoadingReports ?? true
        return Button { selectedTab = .reports } label: {
            HStack(spacing: Space.s16) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(open > 0 ? Color.benah.dangerTint : Color.benah.successTint)
                    .frame(width: 52, height: 52)
                    .overlay {
                        BenahIconView(open > 0 ? .alert : .check, size: 22)
                            .foregroundStyle(open > 0 ? Color.benah.danger : Color.benah.success)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(open == 1 ? "1 open report" : "\(open) open reports")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                        .redacted(reason: loading ? .placeholder : [])
                    Text(model?.averageText ?? (open > 0 ? "Needs your attention" : "Nothing needs you right now"))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
            .benahCard()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Reports")
    }

    // MARK: Numbers

    private var numbers: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Benah today")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)

            if let error = model?.countsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }

            let c = model?.counts
            LazyVGrid(columns: columns, spacing: Space.s12) {
                Button { showAccounts(.all) } label: {
                    StatTile(icon: .users, label: "People", value: c?.people)
                }
                Button { showAccounts(.restricted) } label: {
                    StatTile(icon: .ban, label: "Restricted", value: c?.restricted, tone: .danger)
                }
                NavigationLink { AdminGroupsView(module: .jamiya, phase: .active) } label: {
                    StatTile(icon: .jamiya, label: "Jam'iyas running", value: c?.jamiyasActive, module: .jamiya)
                }
                NavigationLink { AdminGroupsView(module: .jamiya, phase: .waiting) } label: {
                    StatTile(icon: .jamiya, label: "Jam'iyas waiting", value: c?.jamiyasWaiting, module: .jamiya)
                }
                NavigationLink { AdminGroupsView(module: .lammah) } label: {
                    StatTile(icon: .lammah, label: "Lammahs coming up", value: c?.lammahs, module: .lammah)
                }
                NavigationLink { AdminGroupsView(module: .qattah, phase: .active) } label: {
                    StatTile(icon: .qattah, label: "Qattahs collecting", value: c?.qattahsOpen, module: .qattah)
                }
            }
            .buttonStyle(.plain)

            NavigationLink { AdminGroupsView() } label: {
                HStack {
                    Text("Browse all groups")
                        .benahFont(.labelM)
                    Spacer()
                    BenahIconView(.chevron, size: 14)
                }
                .foregroundStyle(Color.benah.brandNavy)
                .benahCard(padding: Space.s12)
            }
            .buttonStyle(.plain)
        }
    }

    /// The People / Restricted numbers open the Accounts tab, already filtered.
    private func showAccounts(_ filter: AccountFilter) {
        accountsFilter = filter
        selectedTab = .accounts
    }

    // MARK: Last 5 weeks

    private var trends: some View {
        let weeks = model?.weeks ?? []
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last 5 weeks")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Text("per week")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Chart {
                ForEach(weeks) { week in
                    BarMark(x: .value("Week", week.start, unit: .weekOfYear),
                            y: .value("Count", week.reports))
                        .foregroundStyle(by: .value("Series", "Reports"))
                        .position(by: .value("Series", "Reports"))
                    if let members = week.newMembers {
                        BarMark(x: .value("Week", week.start, unit: .weekOfYear),
                                y: .value("Count", members))
                            .foregroundStyle(by: .value("Series", "New members"))
                            .position(by: .value("Series", "New members"))
                    }
                }
            }
            .chartForegroundStyleScale(["Reports": Color.benah.danger, "New members": Color.benah.brandNavy])
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
                }
            }
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 180)
            .accessibilityLabel("Reports and new members per week, last 5 weeks")
            .benahCard()
        }
    }

    // MARK: Newest reports

    @ViewBuilder private var newestReports: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Newest reports")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if (model?.openCount ?? 0) > 0 {
                    Button("View all") { selectedTab = .reports }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                }
            }

            if let error = model?.reportsError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            } else if let reports = model?.newestOpen, !reports.isEmpty {
                VStack(spacing: 0) {
                    ForEach(reports) { report in
                        // Opens the report itself, like a row in the Reports tab.
                        NavigationLink { AdminReportDetailView(report: report) } label: {
                            ReportRow(report: report)
                        }
                        .buttonStyle(.plain)
                        if report.id != reports.last?.id {
                            Divider().padding(.leading, 56)
                        }
                    }
                }
                .benahCard(padding: Space.s12)
            } else if !(model?.isLoadingReports ?? true) {
                Text("No open reports. When someone uses \"Report a problem\" in a group, it shows here.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .benahCard()
            }
        }
    }
}

// MARK: - Pieces

/// One number on the Overview: icon, big value, label.
private struct StatTile: View {
    let icon: BenahIcon
    let label: String
    let value: Int?
    var module: Module? = nil
    var tone: BadgeTone? = nil

    private var fg: Color { module?.color ?? tone?.foreground ?? Color.benah.brandNavy }
    private var bg: Color { module?.tint ?? tone?.background ?? Color.benah.brandNavyTint }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(bg)
                .frame(width: 36, height: 36)
                .overlay { BenahIconView(icon, size: 18).foregroundStyle(fg) }
            Text(value.map(String.init) ?? "00")
                .benahFont(.amountM)
                .foregroundStyle(Color.benah.textPrimary)
                .redacted(reason: value == nil ? .placeholder : [])
            Text(label)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value.map(String.init) ?? "loading")")
    }
}

/// One open report: what it's about and how long ago.
private struct ReportRow: View {
    let report: Report

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(report.module?.tint ?? Color.benah.dangerTint)
                .frame(width: 40, height: 40)
                .overlay {
                    BenahIconView(report.module?.icon ?? .flag, size: 18)
                        .foregroundStyle(report.module?.color ?? Color.benah.danger)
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
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: Space.s8) {
                Text(report.createdAt, format: .relative(presentation: .named))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textTertiary)
                BenahIconView(.chevron, size: 12).foregroundStyle(Color.benah.textTertiary)
            }
        }
        .padding(.vertical, Space.s8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
