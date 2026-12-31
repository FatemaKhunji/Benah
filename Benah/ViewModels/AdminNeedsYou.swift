// AdminNeedsYou.swift
// Task X1 (Sarah Aljannusani): what the Overview's "Needs you" card and the bell show.
// Both are worked out from data the Overview already listens to (reports, announcements),
// so nothing new is saved in Firestore. Pure functions, so the unit tests can check them.

import Foundation

/// One line of the "Needs you" card.
struct AdminTodo: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case newReports, mine, appeals, questions, announcement, spike, pauseRequest }
    enum Goal: Equatable, Sendable {
        case reports(ReportTab, ReportKind = .reports), manage
        /// The page about many reports in one feature, from this time on.
        case spike(Module, since: Date)
    }

    let kind: Kind
    let title: String
    let detail: String
    let goal: Goal
    /// Two spikes (Jam'iya and Qattah) are two rows, so the title is part of the id.
    var id: String { "\(kind.rawValue)-\(title)" }
}

/// One line on the Notifications page (the bell).
struct AdminNotice: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case newReport, newAppeal, newQuestion, resolved, announcementEnded, pauseEnded, pauseByAdmin }

    let kind: Kind
    let date: Date
    let title: String
    let detail: String
    /// The report it's about (tapping opens it).
    var reportId: String? = nil
    /// A pause another admin started: the super admin can make it longer from the bell.
    var module: Module? = nil
    var asks = false
    var id: String { "\(kind.rawValue)-\(reportId ?? detail)-\(date.timeIntervalSince1970)" }
}

/// The bell's old switches on the shared Preferences screen. Administrators have
/// AdminPreferencesView now, where a switch stops only the pop-up, so nothing reads these.
enum AdminNoticePrefs {
    static let resolvedKey = "benah.admin.notice.resolved"
    static let pausesKey = "benah.admin.notice.pauses"
    static let announcementsKey = "benah.admin.notice.announcements"
}

/// The pop-ups an admin can switch off, in the order Preferences shows them.
extension AdminNotice.Kind {
    static func popUps(superAdmin: Bool) -> [Self] {
        [.newReport, .newAppeal, .newQuestion, .resolved]
            // Only the super admin is told when another admin pauses something.
            + (superAdmin ? [.pauseByAdmin] : [])
            + [.pauseEnded, .announcementEnded]
    }

    var popUpTitle: String {
        switch self {
        case .newReport: "New reports"
        case .newAppeal: "New appeals"
        case .newQuestion: "New questions"
        case .resolved: "Handled by other admins"
        case .pauseByAdmin: "Pauses by other admins"
        case .pauseEnded: "Pauses that ended"
        case .announcementEnded: "Announcements that ended"
        }
    }

    var popUpSubtitle: String {
        switch self {
        case .newReport: "A member reported a problem"
        case .newAppeal: "A restricted member asks to be let back"
        case .newQuestion: "A member asked the Benah team"
        case .resolved: "A report resolved or a question answered"
        case .pauseByAdmin: "They paused a feature or ask for longer"
        case .pauseEnded: "A paused feature is working again"
        case .announcementEnded: "An announcement ended by itself"
        }
    }

    /// How it's written in the profile, next to the members' own topics.
    fileprivate var savedName: String { "admin.\(rawValue)" }
}

extension AppUser {
    /// The admin pop-ups this admin switched off. Everything is on until then.
    var popUpsOff: Set<AdminNotice.Kind> {
        get {
            let saved = Set(disabledNotificationTopics ?? [])
            return Set(AdminNotice.Kind.popUps(superAdmin: true).filter { saved.contains($0.savedName) })
        }
        set {
            let mine = Set(AdminNotice.Kind.popUps(superAdmin: true).map(\.savedName))
            let others = (disabledNotificationTopics ?? []).filter { !mine.contains($0) }
            disabledNotificationTopics = (others + newValue.map(\.savedName)).sorted()
        }
    }
}

enum AdminNeedsYou {
    /// New reports nobody took, my reports in progress, appeals waiting, and announcements
    /// that are still showing. Empty when nothing needs the admin.
    static func todos(reports: [Report], announcements: [Announcement], me: String,
                      now: Date = .now, features: FeatureStatus? = nil, superAdmin: Bool = false) -> [AdminTodo] {
        var items: [AdminTodo] = []
        // Super admin: another admin asked for a longer pause (30 Dec). Opens Manage.
        if superAdmin {
            for module in Module.allCases {
                guard let p = features?.pause(module), p.isActive(at: now), p.asksSuperAdmin, p.byId != me else { continue }
                items.append(AdminTodo(kind: .pauseRequest,
                                       title: "\(p.byName ?? "An admin") asks to pause \(module.displayName) \(p.askText)",
                                       detail: p.until.map { "Ends \($0.formatted(date: .omitted, time: .shortened)) · answer in Manage or the bell" } ?? "Answer in Manage or the bell",
                                       goal: .manage))
            }
        }
        // Many reports about one feature in the last hour: what they have in common, and a page
        // to deal with them. It never pauses anything by itself, and it goes away once
        // there are none left for this admin to take.
        for module in Module.allCases {
            guard let spike = AdminReportSpike.current(module, in: reports, me: me, now: now), let since = spike.oldest else { continue }
            items.append(AdminTodo(kind: .spike,
                                   title: "\(spike.reports.count) reports in \(module.displayName) in the last hour",
                                   detail: spike.summary,
                                   goal: .spike(module, since: since)))
        }
        // (A pause that ended is in the bell now, see `notices`: it's news, not a task.)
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
            // Opens Mine on the kind they all are, or on All when they're mixed (a report
            // and a question), so the count on the Reports page matches this row.
            let kind: ReportKind = asks == mine.count ? .questions
                : mine.allSatisfy(\.isAppeal) ? .appeals
                : mine.allSatisfy({ !$0.isAppeal && !$0.isAsk }) ? .reports : .all
            items.append(AdminTodo(kind: .mine,
                                   title: title,
                                   detail: asks == mine.count ? "Reply when you're ready" : "Resolve them when you're done",
                                   goal: .reports(.mine, kind)))
        }
        // (A showing announcement isn't a task: Manage shows it, with End.)
        return items
    }

    /// The last 30 days, newest first: new reports, appeals and questions (only while nobody
    /// has taken them, so the bell never shows something already dealt with), what other
    /// admins resolved, and announcements that ended by themselves.
    static func notices(reports: [Report], announcements: [Announcement], me: String,
                        now: Date = .now, days: Double = 30, features: FeatureStatus? = nil,
                        superAdmin: Bool = false) -> [AdminNotice] {
        let since = now.addingTimeInterval(-days * 24 * 3600)
        var items: [AdminNotice] = []
        // Super admin: a pause another admin started that is still on, with Make longer
        // (their request, 30 Dec).
        if superAdmin {
            for module in Module.allCases {
                guard let p = features?.pause(module), p.isActive(at: now), let by = p.byId, by != me,
                      let started = p.startedAt else { continue }
                let until = p.until.map { "until \($0.formatted(date: .omitted, time: .shortened))" } ?? "until it's turned on"
                items.append(AdminNotice(kind: .pauseByAdmin, date: started,
                                         title: p.asksSuperAdmin
                                             ? "\(p.byName ?? "An admin") asks to pause \(module.displayName) \(p.askText)"
                                             : "\(p.byName ?? "An admin") paused \(module.displayName)",
                                         detail: "\(p.whatText(module).prefix(1).uppercased() + p.whatText(module).dropFirst()) · \(p.onlyNewAccounts ? "new accounts" : "everyone") · \(until)",
                                         module: module, asks: p.asksSuperAdmin))
            }
        }
        // A pause ended (turned on again or ran out): watch for new reports about it.
        for module in Module.allCases {
            guard let ended = features?.pause(module)?.finishedAt(now: now), ended >= since else { continue }
            let reportsSince = reports.filter { $0.module == module && $0.createdAt > ended && ReportKind.reports.matches($0) }.count
            items.append(AdminNotice(kind: .pauseEnded, date: ended,
                                     title: "\(module.displayName) is working again",
                                     detail: reportsSince == 0 ? "The pause ended · no new reports since"
                                         : "The pause ended · \(reportsSince) new \(reportsSince == 1 ? "report" : "reports") since, check them"))
        }
        for r in reports {
            // New reports, appeals and questions are in Needs you (things to do), not here.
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
