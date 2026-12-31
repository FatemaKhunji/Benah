// AdminOverviewViewModel.swift
// Task X1 (Sarah Aljannusani): the administrator's Overview tab.
//
//   • Numbers: people, restricted accounts, Jam'iyas waiting / running, Lammahs and
//     Qattahs collecting. Counted on the server (DataStore.count), so the admin's phone
//     never downloads everyone's data just to show a number.
//   • Reports: listened to live, so a new "Report a problem" appears at once.
//   • Last 5 weeks: reports (from the live list) and new members (counted on the server).
//   • Average time to resolve, from the resolved reports.
//
// Only staff (a document admins/{uid}) may count or list these collections; see
// firebase/firestore.rules.

import Foundation
import Observation

/// The numbers on the Overview.
struct AdminCounts: Equatable, Sendable {
    var people = 0
    var restricted = 0
    var jamiyasWaiting = 0
    var jamiyasActive = 0
    var lammahs = 0
    var qattahsOpen = 0
}

/// One week on the "Last 5 weeks" chart.
struct AdminWeek: Identifiable, Equatable, Sendable {
    let start: Date
    var reports: Int
    var newMembers: Int?
    var id: Date { start }
}

@Observable @MainActor
final class AdminOverviewViewModel {
    private let store: DataStore
    private let now: () -> Date

    private(set) var counts: AdminCounts?
    private(set) var countsError: String?
    private(set) var reports: [Report] = []
    private(set) var reportsError: String?
    /// True until the first list of reports arrives.
    private(set) var isLoadingReports = true
    /// New members per week, oldest first (nil until loaded).
    private(set) var newMembersPerWeek: [Int]?
    /// True until the first answer about new members, so the chart appears complete.
    private(set) var isLoadingNewMembers = true
    /// For "Needs you" and the bell: which announcements are showing.
    private(set) var announcements: [Announcement] = []

    init(store: DataStore, now: @escaping () -> Date = { .now }) {
        self.store = store
        self.now = now
    }

    /// How many reports still need an answer.
    var openCount: Int { Self.newestOpen(reports, limit: Int.max).count }

    /// The 5 newest reports nobody has taken, for the "New reports" list.
    var newestOpen: [Report] { Self.newestOpen(reports, limit: 5) }

    /// "6 h" or "3 days" for the Benah today card, or nil when nothing has been resolved yet.
    var averageResolveText: String? {
        Self.averageResolveHours(reports).map { Self.durationText(hours: $0) }
    }

    /// The chart's 5 weeks, oldest first.
    var weeks: [AdminWeek] {
        let starts = Self.weekStarts(endingAt: now(), count: 5)
        let reportCounts = Self.weeklyCounts(reports.map(\.createdAt), weekStarts: starts)
        return starts.indices.map { i in
            AdminWeek(start: starts[i], reports: reportCounts[i], newMembers: newMembersPerWeek?[i])
        }
    }

    /// Loads every number at the same time. Pull to refresh calls it again.
    func loadCounts() async {
        do {
            // People = members only, the same as Accounts → Users (admins aren't counted).
            async let everyone = store.count(in: FirestorePath.users)
            async let admins = store.count(in: FirestorePath.users, whereField: "role", equals: "admin")
            async let restricted = store.count(in: FirestorePath.users, whereField: "status", equals: "limited")
            async let waiting = store.count(in: FirestorePath.jamiyas, whereField: "status", equals: "waiting")
            async let active = store.count(in: FirestorePath.jamiyas, whereField: "status", equals: "active")
            // Lammahs coming up = all of them minus the finished ones (planning or confirmed),
            // so every group number on the Overview means "active right now".
            async let lammahsAll = store.count(in: FirestorePath.lammahs)
            async let lammahsDone = store.count(in: FirestorePath.lammahs, whereField: "stage", equals: "completed")
            async let qattahs = store.count(in: FirestorePath.qattahs, whereField: "status", equals: "open")
            let members = try await everyone - admins
            counts = try await AdminCounts(people: max(members, 0), restricted: restricted,
                                           jamiyasWaiting: waiting, jamiyasActive: active,
                                           lammahs: max(lammahsAll - lammahsDone, 0), qattahsOpen: qattahs)
            countsError = nil
        } catch {
            // Stopped because another page opened: it loads again on the way back.
            if Task.isCancelled { return }
            countsError = "Couldn't load the numbers. Pull down to try again."
        }
        await loadNewMembers()
        if !Task.isCancelled { isLoadingNewMembers = false }
    }

    /// New members for each of the chart's weeks (5 small server counts).
    private func loadNewMembers() async {
        let starts = Self.weekStarts(endingAt: now(), count: 5)
        var result: [Int] = []
        for (i, start) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1] : start.addingTimeInterval(7 * 24 * 3600)
            guard let n = try? await store.count(in: FirestorePath.users, dateField: "createdAt",
                                                 from: start, to: end) else { return }
            result.append(n)
        }
        newMembersPerWeek = result
    }

    /// "Needs you": what this admin should look at now.
    func todos(me: String, superAdmin: Bool = false) -> [AdminTodo] {
        AdminNeedsYou.todos(reports: reports, announcements: announcements, me: me, now: now(),
                            features: FeatureFlags.shared.status, superAdmin: superAdmin)
    }

    /// The bell's list.
    func notices(me: String, superAdmin: Bool = false) -> [AdminNotice] {
        AdminNeedsYou.notices(reports: reports, announcements: announcements, me: me, now: now(),
                              features: FeatureFlags.shared.status, superAdmin: superAdmin)
            .filter { AdminNoticePrefs.wants($0.kind) }
    }

    /// Keeps `announcements` up to date while the Overview is open (call from `.task`).
    func listenToAnnouncements() async {
        do {
            for try await items in store.listen(Announcement.self, in: FirestorePath.announcements) {
                announcements = items
            }
        } catch {
            announcements = []
        }
    }

    /// Keeps `reports` up to date while the Overview is open (call from `.task`).
    func listenToReports() async {
        do {
            for try await items in store.listen(Report.self, in: FirestorePath.reports) {
                reports = items
                reportsError = nil
                isLoadingReports = false
            }
        } catch {
            reportsError = "Couldn't load reports."
            isLoadingReports = false
        }
    }

    // MARK: - Rules (pure, so the unit tests can check them)

    /// New ones only (open, nobody took them yet), newest first, at most `limit`: the same
    /// as Reports → New, so "View all" never opens an empty list.
    nonisolated static func newestOpen(_ reports: [Report], limit: Int) -> [Report] {
        Array(reports
            .filter { $0.status == .open && $0.handlerId == nil && ReportKind.reports.matches($0) }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(limit))
    }

    /// "About Ali · Family circle", or who sent it when nothing else is known.
    nonisolated static func subtitle(for report: Report) -> String {
        var parts: [String] = []
        if let about = report.aboutName, !about.isEmpty { parts.append("About \(about)") }
        if let group = report.groupName, !group.isEmpty { parts.append(group) }
        return parts.isEmpty ? "From \(report.reporterName)" : parts.joined(separator: " · ")
    }

    /// Average hours from a report being sent to being resolved, or nil if none are resolved.
    /// The reports the average is made from: real reports (not questions or appeals)
    /// resolved in the last `days` days, so old test reports stop counting. Newest first.
    nonisolated static func reportsForAverage(_ reports: [Report], now: Date = .now, days: Double = 30) -> [Report] {
        let since = now.addingTimeInterval(-days * 24 * 3600)
        return reports
            .filter { r in
                guard r.status == .resolved, !r.isAsk, !r.isAppeal,
                      let done = r.resolvedAt, done >= r.createdAt else { return false }
                return done >= since
            }
            .sorted { ($0.resolvedAt ?? $0.createdAt) > ($1.resolvedAt ?? $1.createdAt) }
    }

    /// How long one report waited, from sent to resolved, in hours.
    nonisolated static func waitHours(_ report: Report) -> Double {
        guard let done = report.resolvedAt else { return 0 }
        return max(0, done.timeIntervalSince(report.createdAt) / 3600)
    }

    /// The average wait: add every report's wait, then divide by how many there are.
    nonisolated static func averageResolveHours(_ reports: [Report], now: Date = .now) -> Double? {
        let counted = reportsForAverage(reports, now: now)
        guard !counted.isEmpty else { return nil }
        return counted.map(waitHours).reduce(0, +) / Double(counted.count)
    }

    /// 0.5 → "30 min", 6.2 → "6 h", 50 → "2 days".
    nonisolated static func durationText(hours: Double) -> String {
        if hours < 1 { return "\(max(1, Int((hours * 60).rounded()))) min" }
        if hours < 48 { return "\(Int(hours.rounded())) h" }
        return "\(Int((hours / 24).rounded())) days"
    }

    /// The Mondays (start of day) of the last `count` weeks, oldest first, the last one
    /// being this week.
    nonisolated static func weekStarts(endingAt date: Date, count: Int, calendar: Calendar = weekCalendar) -> [Date] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return [] }
        return (0..<count).reversed().compactMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: thisWeek) }
    }

    /// How many `dates` fall in each week that starts at `weekStarts` (sorted, a week long).
    nonisolated static func weeklyCounts(_ dates: [Date], weekStarts: [Date]) -> [Int] {
        weekStarts.indices.map { i in
            let start = weekStarts[i]
            let end = i + 1 < weekStarts.count ? weekStarts[i + 1] : start.addingTimeInterval(7 * 24 * 3600)
            return dates.filter { $0 >= start && $0 < end }.count
        }
    }

    /// Weeks start on Monday, in Bahrain time.
    nonisolated static var weekCalendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = TimeZone(identifier: "Asia/Bahrain") ?? .current
        return c
    }
}
