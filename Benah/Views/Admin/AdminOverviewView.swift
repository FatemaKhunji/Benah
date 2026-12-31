// AdminOverviewView.swift
// Task X1 (Sarah Aljannusani): the administrator's dashboard.
//
//   ┌ "Administrator" + Hello, name
//   ├ Bell (top right): Notifications, with how many are new since you last looked
//   ├ Needs you: new reports, appeals, reports you're handling, the announcement showing
//   ├ Numbers: people, restricted, Jam'iyas running / waiting, Lammahs, Qattahs, average time to resolve a report
//   │   (tap one: People / Restricted open Accounts, the groups open the Groups list)
//   ├ Last 5 weeks: reports and new members per week (Swift Charts)
//   └ New reports nobody has taken yet (up to 5)
//
// Pull down to refresh the numbers; reports update by themselves.

import SwiftUI
import Charts

struct AdminOverviewView: View {
    @Binding var selectedTab: AdminTab
    @Binding var accountsFilter: AccountFilter
    @Binding var reportsTab: ReportTab
    @Binding var reportsKind: ReportKind
    @Environment(\.isSuperAdmin) private var isSuperAdmin
    @Environment(AppSession.self) private var session
    @State private var model: AdminOverviewViewModel?
    /// Bumped when Notifications closes, so the bell's number updates.
    @State private var seenTick = 0
    /// Many reports about one feature: the page opened from its Needs you row.
    @State private var spike: SpikeTarget?

    private var me: String { session.currentUser?.id ?? "" }

    private let columns = [GridItem(.flexible(), spacing: Space.s12),
                           GridItem(.flexible(), spacing: Space.s12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                greeting
                needsYouCard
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
        .adminTabBarRoom()
        .navigationTitle("Overview")
        .toolbar(.hidden, for: .navigationBar)   // the greeting is the header, like the member tabs
        // Not a link in the row: the row goes away once the reports are taken, and it would
        // close the page with it.
        .navigationDestination(item: $spike) { target in
            AdminSpikeView(module: target.module, since: target.since) {
                spike = nil
                selectedTab = .manage
            }
        }
        .refreshable { await model?.loadCounts() }
        .task {
            // Runs again when the admin comes back from another page: the last numbers and
            // reports stay on screen while they update, instead of the grey shapes again.
            let model = self.model ?? AdminOverviewViewModel(store: session.store)
            self.model = model
            async let numbers: Void = model.loadCounts()
            async let reports: Void = model.listenToReports()
            async let announcements: Void = model.listenToAnnouncements()
            _ = await (numbers, reports, announcements)
        }
    }

    // MARK: Greeting

    private var greeting: some View {
        HStack(alignment: .top) {
            AdminHeader(overline: "Administrator", title: "Hello, \(session.currentUser?.firstName ?? "there")")
                .accessibilityElement(children: .combine)
            bell
        }
    }

    /// The bell: Notifications, with a red number for what's new since the last look.
    private var bell: some View {
        let notices = model?.notices(me: me, superAdmin: isSuperAdmin) ?? []
        let unseen = { _ = seenTick; return AdminNeedsYou.unseenCount(notices, seenAt: AdminNoticesSeen.get(me)) }()
        return NavigationLink {
            if let model {
                AdminNotificationsView(model: model)
                    .onDisappear { seenTick += 1 }
            }
        } label: {
            BenahIconView(.bell, size: 20)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.benah.bgSurface))
                .overlay(alignment: .topTrailing) {
                    if unseen > 0 {
                        Text(unseen > 9 ? "9+" : "\(unseen)")
                            .benahFont(.labelS)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Color.benah.danger))
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(model == nil)
        .accessibilityLabel(unseen > 0 ? "Notifications, \(unseen) new" : "Notifications")
    }

    // MARK: Needs you

    /// What to look at now. Each line opens the right place; "Nothing needs you" when empty.
    @ViewBuilder private var needsYouCard: some View {
        let loading = model?.isLoadingReports ?? true
        let todos = model?.todos(me: me, superAdmin: isSuperAdmin) ?? []
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Needs you")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
            }
            VStack(spacing: 0) {
                if loading {
                    AdminSkeletonRows(count: 2, padding: Space.s8)
                } else if todos.isEmpty {
                    HStack(spacing: Space.s12) {
                        todoIcon(.check, tint: Color.benah.successTint, color: Color.benah.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nothing needs you right now")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("New reports and appeals show here.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, Space.s8)
                } else {
                    ForEach(todos) { todo in
                        Button { open(todo.goal) } label: { todoRow(todo) }
                            .buttonStyle(.plain)
                        if todo.id != todos.last?.id { Divider().padding(.leading, 56) }
                    }
                }
            }
            .benahCard(padding: Space.s12)
        }
    }

    private func todoRow(_ todo: AdminTodo) -> some View {
        HStack(spacing: Space.s12) {
            switch todo.kind {
            case .newReports: todoIcon(.flag, tint: Color.benah.dangerTint, color: Color.benah.danger)
            case .appeals: todoIcon(.shield, tint: Color.benah.warningTint, color: Color.benah.warning)
            case .questions: todoIcon(.info, tint: Color.benah.brandNavyTint, color: Color.benah.brandNavy)
            case .mine: todoIcon(.user, tint: Color.benah.brandNavyTint, color: Color.benah.brandNavy)
            case .announcement: todoIcon(.message, tint: Color.benah.brandNavyTint, color: Color.benah.brandNavy)
            case .spike: todoIcon(.alert, tint: Color.benah.warningTint, color: Color.benah.warning)
            case .pauseRequest: todoIcon(.clock, tint: Color.benah.warningTint, color: Color.benah.warning)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(todo.detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Space.s8)
            BenahIconView(.chevron, size: 12).foregroundStyle(Color.benah.textTertiary)
        }
        .padding(.vertical, Space.s8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func todoIcon(_ icon: BenahIcon, tint: Color, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(tint)
            .frame(width: 40, height: 40)
            .overlay { BenahIconView(icon, size: 18).foregroundStyle(color) }
    }

    private func open(_ goal: AdminTodo.Goal) {
        switch goal {
        case .reports(let tab, let kind):
            reportsTab = tab
            reportsKind = kind
            selectedTab = .reports
        case .manage:
            selectedTab = .manage
        case .spike(let module, let since):
            spike = SpikeTarget(module: module, since: since)
        }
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
            let failed = model?.countsError != nil
            LazyVGrid(columns: columns, spacing: Space.s12) {
                Button { showAccounts(.all) } label: {
                    StatTile(icon: .users, label: "People", value: c?.people, failed: failed)
                }
                Button { showAccounts(.restricted) } label: {
                    StatTile(icon: .ban, label: "Restricted", value: c?.restricted, failed: failed, tone: .danger)
                }
                NavigationLink { AdminGroupsView(module: .jamiya, phase: .active) } label: {
                    StatTile(icon: .jamiya, label: "Jam'iyas running", value: c?.jamiyasActive, failed: failed, module: .jamiya)
                }
                NavigationLink { AdminGroupsView(module: .jamiya, phase: .waiting) } label: {
                    StatTile(icon: .jamiya, label: "Jam'iyas waiting", value: c?.jamiyasWaiting, failed: failed, module: .jamiya)
                }
                NavigationLink { AdminGroupsView(module: .lammah) } label: {
                    StatTile(icon: .lammah, label: "Lammahs coming up", value: c?.lammahs, failed: failed, module: .lammah)
                }
                NavigationLink { AdminGroupsView(module: .qattah, phase: .active) } label: {
                    StatTile(icon: .qattah, label: "Qattahs collecting", value: c?.qattahsOpen, failed: failed, module: .qattah)
                }
            }
            .buttonStyle(.plain)

            // How fast reports get resolved. Hidden until at least one report is resolved.
            if let average = model?.averageResolveText {
                // Tap: the reports it's made from, and the maths.
                NavigationLink {
                    AdminAverageView(reports: model?.reports ?? [])
                } label: {
                    AverageTile(value: average)
                }
                .buttonStyle(.plain)
            } else if model?.isLoadingReports ?? true {
                AverageTile(value: nil)
            }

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
        let loading = (model?.isLoadingReports ?? true) || (model?.isLoadingNewMembers ?? true)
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
            if loading {
                AdminChartSkeleton().benahCard()
            } else {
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
    }

    // MARK: Newest reports

    @ViewBuilder private var newestReports: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("New reports")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if (model?.openCount ?? 0) > 0 {
                    Button("View all") { reportsTab = .new; reportsKind = .reports; selectedTab = .reports }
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
            } else if model?.isLoadingReports ?? true {
                VStack(spacing: 0) { AdminSkeletonRows(count: 3, padding: Space.s8) }
                    .benahCard(padding: Space.s12)
            } else {
                Text("No new reports. When someone uses \"Report a problem\" in a group, it shows here.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .benahCard()
            }
        }
    }
}

// MARK: - Pieces

private struct SpikeTarget: Hashable {
    let module: Module
    let since: Date
}

/// One number on the Overview: icon, big value, label.
private struct StatTile: View {
    let icon: BenahIcon
    let label: String
    /// nil: not loaded yet (a grey block), or "–" when it couldn't be loaded.
    let value: Int?
    var failed = false
    var module: Module? = nil
    var tone: BadgeTone? = nil

    private var fg: Color { module?.homeText ?? tone?.foreground ?? Color.benah.brandNavy }
    private var bg: Color { module?.homeTint ?? tone?.background ?? Color.benah.brandNavyTint }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(bg)
                .frame(width: 36, height: 36)
                .overlay { BenahIconView(icon, size: 18).foregroundStyle(fg) }
            // The text stays (hidden) under the block, so the tile keeps its height.
            Text(value.map(String.init) ?? "–")
                .benahFont(.amountM)
                .foregroundStyle(Color.benah.textPrimary)
                .opacity(value == nil && !failed ? 0 : 1)
                .overlay(alignment: .leading) {
                    if value == nil, !failed { SkeletonBlock(width: 44, height: 20) }
                }
            Text(label)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value.map(String.init) ?? (failed ? "not loaded" : "loading"))")
    }
}

/// "3 days · Average time to resolve a report", the full width of the grid.

/// How long members wait: the reports the average is made from, and the maths.
struct AdminAverageView: View {
    let reports: [Report]
    /// The day looked at (nil = the whole 30 days), by the day a report was resolved.
    @State private var day: Date?

    /// Every report counted in the 30 days.
    private var all: [Report] { AdminOverviewViewModel.reportsForAverage(reports) }
    private func resolvedDay(_ r: Report) -> Date { r.resolvedAt ?? r.createdAt }
    /// The reports of the chosen day, or all of them.
    private var counted: [Report] {
        guard let day else { return all }
        return all.filter { Calendar.current.isDate(resolvedDay($0), inSameDayAs: day) }
    }
    private var hours: [Double] { counted.map(AdminOverviewViewModel.waitHours) }
    private var total: Double { hours.reduce(0, +) }
    private func text(_ h: Double) -> String { AdminOverviewViewModel.durationText(hours: h) }

    var body: some View {
        List {
            Section {
                AdminHeader(overline: "How long members wait", title: "Average time")
                    .adminListHeaderRow()
            }
            if !all.isEmpty {
                // Same date choice as the action log: the whole 30 days, or one day.
                Section {
                    AdminDayPicker(days: AdminDayPicker.days(of: all.map(resolvedDay)),
                                   count: { d in all.filter { Calendar.current.isDate(resolvedDay($0), inSameDayAs: d) }.count },
                                   selection: $day, allTitle: "30 days")
                        .adminCardRow()
                } header: {
                    Text("Date resolved")
                }
            }
            if counted.isEmpty {
                Section {
                    Text(all.isEmpty ? "No reports were resolved in the last 30 days."
                                     : "No reports were resolved on this day.")
                        .foregroundStyle(Color.benah.textSecondary)
                }
            } else {
                // The average in its colour: green within a day, orange within a week, red after.
                Section {
                    let average = total / Double(counted.count)
                    let look = WaitLook(hours: average)
                    VStack(alignment: .leading, spacing: Space.s8) {
                        HStack(spacing: Space.s8) {
                            Image(systemName: "clock").foregroundStyle(look.color)
                            Text(look.label).benahFont(.labelM).foregroundStyle(look.color)
                        }
                        Text(text(average))
                            .benahFont(.amountL)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(day == nil
                             ? "on average, from when a member sends a report to when an admin resolves it."
                             : "on average for the reports resolved that day, from when they were sent.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .padding(Space.s16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(look.tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .adminCardRow()
                }
                Section {
                    AdminIconRow(icon: "checkmark.circle", label: "Reports resolved", value: "\(counted.count)")
                    AdminIconRow(icon: "plus.circle", label: "All their waits added up", value: text(total))
                    AdminIconRow(icon: "divide.circle", label: "Divided by \(counted.count)",
                                 value: text(total / Double(counted.count)))
                    if let fastest = hours.min(), let slowest = hours.max(), counted.count > 1 {
                        AdminIconRow(icon: "hare", label: "Fastest", value: text(fastest),
                                     color: Color.benah.success, tint: Color.benah.successTint)
                        AdminIconRow(icon: "tortoise", label: "Slowest", value: text(slowest),
                                     color: Color.benah.danger, tint: Color.benah.dangerTint)
                    }
                } header: {
                    Text("How it's worked out")
                } footer: {
                    Text(day == nil
                         ? "Only reports from the last 30 days. Questions and appeals aren't counted. If this number goes up, members are waiting longer and reports are piling up."
                         : "Only the reports resolved on this day. Questions and appeals aren't counted.")
                }
                Section {
                    ForEach(counted) { report in
                        NavigationLink { AdminReportDetailView(report: report) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(report.reason)
                                        .benahFont(.bodyMStrong)
                                        .foregroundStyle(Color.benah.textPrimary)
                                        .lineLimit(1)
                                    Text("Sent \(report.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))"
                                         + (report.resolvedByName.map { " · resolved by \($0)" } ?? ""))
                                        .benahFont(.caption)
                                        .foregroundStyle(Color.benah.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                let wait = AdminOverviewViewModel.waitHours(report)
                                let look = WaitLook(hours: wait)
                                Text(text(wait))
                                    .benahFont(.labelM)
                                    .foregroundStyle(look.color)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(look.tint, in: Capsule())
                            }
                        }
                    }
                } header: {
                    Text("Each report")
                } footer: {
                    Text("Green: within a day. Orange: within a week. Red: longer than a week.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .navigationTitle("Average time")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// How long a member waited, as a colour and a word (the colour never says it alone).
struct WaitLook {
    let color: Color
    let tint: Color
    let label: String

    init(hours: Double) {
        if hours <= 24 {
            (color, tint, label) = (Color.benah.success, Color.benah.successTint, "Quick: within a day")
        } else if hours <= 24 * 7 {
            (color, tint, label) = (Color.benah.warning, Color.benah.warningTint, "Within a week")
        } else {
            (color, tint, label) = (Color.benah.danger, Color.benah.dangerTint, "Slow: more than a week")
        }
    }
}

private struct AverageTile: View {
    /// nil while the reports load.
    let value: String?

    var body: some View {
        HStack(spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.benah.brandNavyTint)
                .frame(width: 36, height: 36)
                .overlay { BenahIconView(.clock, size: 18).foregroundStyle(Color.benah.brandNavy) }
            VStack(alignment: .leading, spacing: 2) {
                Text(value ?? "–")
                    .benahFont(.amountM)
                    .foregroundStyle(Color.benah.textPrimary)
                    .opacity(value == nil ? 0 : 1)
                    .overlay(alignment: .leading) {
                        if value == nil { SkeletonBlock(width: 80, height: 20) }
                    }
                Text("Average time to resolve a report")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: 0)
            if value != nil {
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Average time to resolve a report: \(value ?? "loading")")
        .accessibilityHint(value == nil ? "" : "Shows how it's worked out")
    }
}

/// One open report: what it's about and how long ago.
private struct ReportRow: View {
    let report: Report

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(report.module?.homeTint ?? Color.benah.dangerTint)
                .frame(width: 40, height: 40)
                .overlay {
                    BenahIconView(report.module?.icon ?? .flag, size: 18)
                        .foregroundStyle(report.module?.homeText ?? Color.benah.danger)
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
