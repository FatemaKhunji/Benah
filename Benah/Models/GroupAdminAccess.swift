// GroupAdminAccess.swift
// Which admin may use the group controls (review, remove someone, close, delete), the same in
// Jam'iya, Lammah and Qattah. 31 Dec (Sarah): any admin while nobody has reported the group;
// once it's reported, only the admin who took the report, until they give it back. Checked here
// for a clear message, and in firebase/firestore.rules.

import Foundation

enum GroupAdminAccess {
    /// The report that lets this admin change the group, or nil when it isn't reported (then any
    /// admin can). Throws with the reason when they may not.
    static func reportId(for group: AdminGroup, in reports: [Report], admin: String) throws -> String? {
        let open = openReports(about: group.id, in: reports)
        guard !open.isEmpty else { return nil }
        let name = group.module.displayName
        guard group.hostId != admin, !group.memberIds.contains(admin) else {
            throw AdminError.blocked("You're in this \(name), so another admin has to decide.")
        }
        let mine = open.first { $0.handlerId == admin }
        if let taken = open.first(where: { $0.handlerId != nil && $0.handlerId != admin }) {
            // Two admins took one each before that was stopped, or at the same moment.
            if mine != nil {
                throw AdminError.blocked("You and \(taken.handlerName ?? "another admin") each have a report about this \(name). One of you has to give theirs back first.")
            }
            throw AdminError.blocked("\(taken.handlerName ?? "Another admin") is handling a report about this \(name), so only they can change it. You can once they give it back.")
        }
        guard let mine else { throw AdminError.blocked("This \(name) was reported. Take the report first.") }
        return mine.id
    }

    /// One admin at a time for a group: the open report about the same group that another admin
    /// already has, so this one can't be taken until they give it back or resolve it.
    static func heldByAnother(_ report: Report, in reports: [Report], admin: String) -> Report? {
        guard let groupId = report.groupId, !report.isAsk, !report.isAppeal else { return nil }
        return openReports(about: groupId, in: reports)
            .first { $0.id != report.id && $0.handlerId != nil && $0.handlerId != admin }
    }

    private static func openReports(about groupId: String, in reports: [Report]) -> [Report] {
        reports.filter { $0.groupId == groupId && $0.status == .open && !$0.isAsk && !$0.isAppeal }
    }

    /// Lammah: what the others hear when removing someone settled the date or the place (nil: nothing did).
    static func news(before: Lammah, after: Lammah) -> (title: String, body: String)? {
        if before.stage != .confirmed, after.stage == .confirmed {
            let place = after.confirmedVenue.map { " at \($0.name)" } ?? ""
            return ("\(after.title) is confirmed", "\(after.confirmedWhenText ?? "Date set")\(place).")
        }
        if before.confirmedDate == nil, let day = after.confirmedDate {
            return ("\(after.title) is on \(day.lammahShortDay)", "Next: choose where to meet.")
        }
        return nil
    }
}
