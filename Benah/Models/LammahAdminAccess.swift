// LammahAdminAccess.swift
// Who among the admins may change a Lammah (remove someone, cancel it, delete it).
// 31 Dec (Sarah): while it's reported, only the admin who took the report. Checked here for a
// clear message, and in firebase/firestore.rules.

import Foundation

enum LammahAdminAccess {
    /// The report that lets this admin change the Lammah, or nil when it isn't reported: then any
    /// admin can, from Groups, like restricting someone nobody reported (31 Dec, Sarah).
    /// Throws with the reason when they may not.
    static func reportId(for lammah: Lammah, in reports: [Report], admin: String) throws -> String? {
        guard !lammah.participantIds.contains(admin) else {
            throw AdminError.blocked("You're in this Lammah, so another admin has to decide.")
        }
        let open = reports.filter { $0.groupId == lammah.id && $0.status == .open && !$0.isAsk && !$0.isAppeal }
        if let mine = open.first(where: { $0.handlerId == admin }) { return mine.id }
        if let taken = open.first(where: { $0.handlerId != nil }) {
            throw AdminError.blocked("\(taken.handlerName ?? "Another admin") is handling a report about this Lammah, so only they can change it.")
        }
        if !open.isEmpty { throw AdminError.blocked("This Lammah was reported. Take the report first.") }
        return nil
    }

    /// What the others hear when removing someone settled the date or the place (nil: nothing did).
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
