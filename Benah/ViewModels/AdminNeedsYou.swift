// AdminNeedsYou.swift
// Task X1 (Sarah Aljannusani): what the Overview's "Needs you" card and the bell show.
// Both are worked out from data the Overview already listens to (reports, announcements),
// so nothing new is saved in Firestore. Pure functions, so the unit tests can check them.

import Foundation

/// One line of the "Needs you" card.
struct AdminTodo: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case newReports, mine, appeals, questions, announcement, spike, watch }
    enum Goal: Equatable, Sendable { case reports(ReportTab, ReportKind = .reports), manage }

    let kind: Kind
    let title: String
    let detail: String
    let goal: Goal
    var id: String { kind.rawValue }
}

/// One line on the Notifications page (the bell).
struct AdminNotice: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case newReport, newAppeal, newQuestion, resolved, announcementEnded }

    let kind: Kind
    let date: Date
    let title: String
    let detail: String
    /// The report it's about (tapping opens it).
    var reportId: String? = nil
    var id: String { "\(kind.rawValue)-\(reportId ?? detail)-\(date.timeIntervalSince1970)" }
}

enum AdminNeedsYou {
    /// New reports nobody took, my reports in progress, appeals waiting, and announcements
    /// that are still showing. Empty when nothing needs the admin.
    /// Reports about one feature in the last hour that make Needs you say "consider looking".
    static let spikeCount = 5

    static func todos(reports: [Report], announcements: [Announcement], me: String,
                      now: Date = .now, features: FeatureStatus? = nil) -> [AdminTodo] {
        var items: [AdminTodo] = []
        // Many reports about one feature in the last hour: look before deciding anything
        // (5 reports can be about the same person). It never pauses anything by itself.
        let lastHour = reports.filter { $0.createdAt > now.addingTimeInterval(-3600) && ReportKind.reports.matches($0) }
        for module in Module.allCases {
            let these = lastHour.filter { $0.module == module }
            guard these.count >= spikeCount else { continue }
            let groups = Set(these.compactMap(\.groupId)).count
            items.append(AdminTodo(kind: .spike,
                                   title: "\(these.count) reports in \(module.displayName) in the last hour",
                                   detail: "About \(groups == 1 ? "1 group" : "\(groups) groups") · consider looking before pausing anything",
                                   goal: .reports(.new, .reports)))
        }
        // A pause ended in the last 24 hours: watch for new reports about it.
        for module in Module.allCases {
            guard let ended = features?.pause(module)?.finishedAt(now: now),
                  now.timeIntervalSince(ended) < 24 * 3600 else { continue }
            let since = reports.filter { $0.module == module && $0.createdAt > ended && ReportKind.reports.matches($0) }.count
            items.append(AdminTodo(kind: .watch,
                                   title: "\(module.displayName) pause ended \(ended.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))",
                                   detail: since == 0 ? "No new reports since · keep an eye on it for 24 hours"
                                                      : "\(since) new \(since == 1 ? "report" : "reports") since · check them",
                                   goal: .reports(.new, .reports)))
        }
        let open = reports.filter { $0.status == .open }
        let new = open.filter { $0.handlerId == nil }
        let appeals = new.filter(\.isAppeal)
        let questions = new.filter(\.isAsk)
        let newReports = new.filter { !$0.isAppeal && !$0.isAsk }
        if !newReports.isEmpty {
            let money = newReports.filter { ReportReason.isPayment($0.reason) }.count
            items.append(AdminTodo(kind: .newReports,
                                   title: newReports.count == 1 ? "1 new report" : "\(newReports.count) new reports",
                                   detail: money > 0 ? "Nobody has taken them yet · \(money) about money"
                                                     : "Nobody has taken them yet",
                                   goal: .reports(.new)))
        }
        if !appeals.isEmpty {
            items.append(AdminTodo(kind: .appeals,
                                   title: appeals.count == 1 ? "1 appeal waiting" : "\(appeals.count) appeals waiting",
                                   detail: "Restricted members making an appeal",
                                   goal: .reports(.new, .appeals)))
        }
        if !questions.isEmpty {
            items.append(AdminTodo(kind: .questions,
                                   title: questions.count == 1 ? "1 new question" : "\(questions.count) new questions",
                                   detail: "Members asking the Benah team",
                                   goal: .reports(.new, .questions)))
        }
        let mine = open.filter { $0.handlerId == me }
        if !mine.isEmpty {
            let asks = mine.filter(\.isAsk).count
            let title: String = switch (mine.count - asks, asks) {
            case (_, 0): mine.count == 1 ? "1 report you're handling" : "\(mine.count) reports you're handling"
            case (0, _): asks == 1 ? "1 question you're answering" : "\(asks) questions you're answering"
            default: "\(mine.count) you're handling"
            }
            items.append(AdminTodo(kind: .mine,
                                   title: title,
                                   detail: asks == mine.count ? "Reply when you're ready" : "Resolve them when you're done",
                                   goal: .reports(.mine, asks == mine.count ? .questions
                                                  : (mine.allSatisfy(\.isAppeal) ? .appeals : .reports))))
        }
        let showing = announcements.filter { $0.isShowing(at: now) }
        if let newest = showing.max(by: { $0.createdAt < $1.createdAt }) {
            let ends = newest.endsAt.map { "ends \($0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))" }
                ?? "until someone ends it"
            items.append(AdminTodo(kind: .announcement,
                                   title: "Announcement showing",
                                   detail: "\"\(newest.title)\" · \(ends)",
                                   goal: .manage))
        }
        return items
    }

    /// The last 30 days, newest first: new reports, appeals and questions (only while nobody
    /// has taken them, so the bell never shows something already dealt with), what other
    /// admins resolved, and announcements that ended by themselves.
    static func notices(reports: [Report], announcements: [Announcement], me: String,
                        now: Date = .now, days: Double = 30) -> [AdminNotice] {
        let since = now.addingTimeInterval(-days * 24 * 3600)
        var items: [AdminNotice] = []
        for r in reports {
            if r.createdAt >= since, r.status == .open, r.handlerId == nil {
                let place = r.groupName ?? "From \(r.reporterName)"
                if r.isAsk {
                    items.append(AdminNotice(kind: .newQuestion, date: r.createdAt,
                                             title: "New question from \(r.reporterName)",
                                             detail: r.reason, reportId: r.id))
                } else {
                    items.append(AdminNotice(kind: r.isAppeal ? .newAppeal : .newReport, date: r.createdAt,
                                             title: r.isAppeal ? "New appeal from \(r.reporterName)" : "New report: \(r.reason)",
                                             detail: r.isAppeal ? "Asking to lift their restriction" : place,
                                             reportId: r.id))
                }
            }
            if r.status == .resolved, let done = r.resolvedAt, done >= since,
               let by = r.resolvedById, by != me {
                items.append(AdminNotice(kind: .resolved, date: done,
                                         title: "\(r.resolvedByName ?? "An admin") \(r.isAsk ? "answered a question" : "resolved a report")",
                                         detail: r.reason, reportId: r.id))
            }
        }
        for a in announcements where a.isActive {
            if let end = a.endsAt, end <= now, end >= since {
                items.append(AdminNotice(kind: .announcementEnded, date: end,
                                         title: "An announcement ended by itself",
                                         detail: a.title))
            }
        }
        return items.sorted { $0.date > $1.date }
    }

    /// How many notices are newer than the last time this admin opened the page.
    static func unseenCount(_ notices: [AdminNotice], seenAt: Date?) -> Int {
        guard let seenAt else { return notices.count }
        return notices.filter { $0.date > seenAt }.count
    }
}

/// When this admin last opened Notifications, kept on this phone only.
enum AdminNoticesSeen {
    private static func key(_ adminId: String) -> String { "adminNoticesSeenAt.\(adminId)" }

    static func get(_ adminId: String, defaults: UserDefaults = .standard) -> Date? {
        let t = defaults.double(forKey: key(adminId))
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func markSeen(_ adminId: String, at date: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(date.timeIntervalSince1970, forKey: key(adminId))
    }
}
