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
        let control: Control
        var id: String { groupId ?? "none" }
    }

    /// Whether this admin may use the group's controls now (31 Dec, Sarah; the same rule as
    /// GroupAdminAccess, which checks it again when they're used).
    enum Control: Equatable, Sendable {
        /// I took a report about it, or none is open.
        case allowed
        case takeFirst
        /// Another admin took a report about it: only they act until they give it back.
        case handled(by: String)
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
    private let me: String
    /// Every open report by group, also older ones: they decide who has the group.
    private let open: [String: [Report]]

    /// Problem reports only (no appeals or questions) about one feature, sent at `since` or later.
    init(_ module: Module, in all: [Report], since: Date, me: String) {
        self.module = module
        self.me = me
        open = Dictionary(grouping: all.filter { $0.status == .open && $0.groupId != nil && ReportKind.reports.matches($0) },
                          by: { $0.groupId ?? "" })
        reports = all
            .filter { $0.module == module && $0.createdAt >= since && ReportKind.reports.matches($0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The feature's spike right now, or nil: fewer than `limit` in the last hour, or
    /// nothing in it this admin could take.
    static func current(_ module: Module, in all: [Report], me: String, now: Date) -> AdminReportSpike? {
        let spike = AdminReportSpike(module, in: all, since: now.addingTimeInterval(-3600), me: me)
        return spike.reports.count >= limit && !spike.takeable.isEmpty ? spike : nil
    }

    /// Still open and nobody took them.
    var waiting: [Report] { reports.filter { $0.status == .open && $0.handlerId == nil } }
    /// The waiting ones I can take: not about a group another admin is already handling, so a
    /// group never ends up with two admins.
    var takeable: [Report] {
        waiting.filter { if case .handled = control(of: $0.groupId) { false } else { true } }
    }
    var oldest: Date? { reports.last?.createdAt }

    private func control(of groupId: String?) -> Control {
        let about = groupId.flatMap { open[$0] } ?? []
        if about.isEmpty || about.contains(where: { $0.handlerId == me }) { return .allowed }
        guard let taken = about.first(where: { $0.handlerId != nil }) else { return .takeFirst }
        return .handled(by: taken.handlerName ?? "Another admin")
    }

    /// One entry per group, the most reported first.
    var groups: [GroupReports] {
        Dictionary(grouping: reports, by: \.groupId)
            .map { id, items in
                GroupReports(groupId: id, name: items.compactMap(\.groupName).first ?? (id == nil ? "Not about a group" : "A group"),
                             reports: items, control: control(of: id))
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
            "Look at \(name) first. Once you take its report, you can act on that group only, and the others carry on."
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
