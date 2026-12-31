// AdminReportSpike.swift
// Task X1 (Sarah Aljannusani): many reports about one feature in a short time.
// "7 reports in the last hour" says nothing by itself, so this works out what they have in
// common (one group, one person, or spread out) and where to look first.
// Pure functions, so the unit tests can check them.

import Foundation

struct AdminReportSpike: Equatable, Sendable {
    /// The reports about one group (nil id: not about a group).
    struct GroupReports: Identifiable, Equatable, Sendable {
        let groupId: String?
        let name: String
        let reports: [Report]
        var id: String { groupId ?? "none" }
    }

    /// What more than half of the reports have in common.
    enum Pattern: Equatable, Sendable {
        case oneSender(String, count: Int)
        case onePerson(String, count: Int)
        case oneGroup(String, count: Int)
        case spread
    }

    /// Reports about one feature in the last hour that put it in Needs you.
    static let limit = 5

    let module: Module
    /// Newest first.
    let reports: [Report]

    /// Problem reports only (no appeals or questions) about one feature, sent at `since` or later.
    init(_ module: Module, in all: [Report], since: Date) {
        self.module = module
        reports = all
            .filter { $0.module == module && $0.createdAt >= since && ReportKind.reports.matches($0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The feature's spike right now, or nil: fewer than `limit` in the last hour, or an admin
    /// already has every one of them (then nothing is waiting for anyone).
    static func current(_ module: Module, in all: [Report], now: Date) -> AdminReportSpike? {
        let spike = AdminReportSpike(module, in: all, since: now.addingTimeInterval(-3600))
        return spike.reports.count >= limit && !spike.waiting.isEmpty ? spike : nil
    }

    /// Still open and nobody took them.
    var waiting: [Report] { reports.filter { $0.status == .open && $0.handlerId == nil } }
    var oldest: Date? { reports.last?.createdAt }

    /// One entry per group, the most reported first.
    var groups: [GroupReports] {
        Dictionary(grouping: reports, by: \.groupId)
            .map { id, items in
                GroupReports(groupId: id, name: items.compactMap(\.groupName).first ?? (id == nil ? "Not about a group" : "A group"),
                             reports: items)
            }
            .sorted { ($0.reports.count, $1.id) > ($1.reports.count, $0.id) }
    }

    var pattern: Pattern {
        // One member sending many comes first: it can make a healthy group look bad.
        if let (id, count) = most(\.reporterId) {
            return .oneSender(reports.first { $0.reporterId == id }?.reporterName ?? "One member", count: count)
        }
        if let (id, count) = most(\.aboutUserId) {
            return .onePerson(reports.first { $0.aboutUserId == id && $0.aboutName != nil }?.aboutName ?? "one member", count: count)
        }
        if let (id, count) = most(\.groupId) {
            return .oneGroup(groups.first { $0.groupId == id }?.name ?? "one group", count: count)
        }
        return .spread
    }

    /// The line under the title in Needs you.
    var summary: String {
        let what: String = switch pattern {
        case .oneSender(let name, let count): "\(part(count)) sent by \(name)"
        case .onePerson(let name, let count): "\(part(count)) about \(name)"
        case .oneGroup(let name, let count): "\(part(count)) about \(name)"
        case .spread: "Spread out, not one group or person"
        }
        return "\(what) · \(waiting.count) not taken yet"
    }

    /// Where to look first.
    var advice: String {
        switch pattern {
        case .oneSender(let name, _):
            "Check what \(name) needs first. This may be one member's problem, not a problem with \(module.displayName)."
        case .onePerson(let name, _):
            "Read what members say about \(name). You can warn or restrict one person from a report."
        case .oneGroup(let name, _):
            "Look at \(name) first. You can put that group under review while you check, and the others carry on."
        case .spread:
            "Read a few and see if they describe the same thing. If they do, it may be a problem in the app."
        }
    }

    /// "All 7" or "5 of 7".
    private func part(_ count: Int) -> String {
        count == reports.count ? "All \(count)" : "\(count) of \(reports.count)"
    }

    /// The value more than half of the reports share.
    private func most(_ key: (Report) -> String?) -> (id: String, count: Int)? {
        let counts = Dictionary(reports.compactMap(key).map { ($0, 1) }, uniquingKeysWith: +)
        guard let top = counts.max(by: { $0.value < $1.value }), top.value * 2 > reports.count else { return nil }
        return (top.key, top.value)
    }
}
