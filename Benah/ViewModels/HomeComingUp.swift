// HomeComingUp.swift
// "Coming up" on Home: the next dates from all my groups.
//   Jam'iya   my next payment, my turn, or the start day while it's still waiting
//   Lammah    a confirmed outing
// Qattahs have no dates. Anything late isn't coming up: its Activity card says so.
// Pure data, so it's easy to test.

import Foundation

struct HomeComingUp: Identifiable, Hashable {
    enum Kind: Hashable { case payment, turn, firstRound, outing }

    let id: String
    let kind: Kind
    let module: Module
    let groupId: String
    let title: String
    let detail: String
    let date: Date

    static func next(jamiyas: [Jamiya], lammahs: [Lammah], me uid: String,
                     now: Date = .now, limit: Int = 3) -> [HomeComingUp] {
        // Only the next payment, not every month's: one Jam'iya would fill the whole list.
        Array(ahead(jamiyas, lammahs, me: uid, now: now, everyPayment: false).prefix(limit))
    }

    /// Every date ahead ("See all"), with all the payments I still have to make.
    static func all(jamiyas: [Jamiya], lammahs: [Lammah], me uid: String, now: Date = .now) -> [HomeComingUp] {
        ahead(jamiyas, lammahs, me: uid, now: now, everyPayment: true)
    }

    /// Dates already in order, split by month: the month's first day and its dates.
    static func byMonth(_ items: [HomeComingUp]) -> [(month: Date, items: [HomeComingUp])] {
        var months: [(month: Date, items: [HomeComingUp])] = []
        for item in items {
            let month = BenahTime.calendar.dateInterval(of: .month, for: item.date)?.start ?? item.date
            if months.last?.month == month {
                months[months.count - 1].items.append(item)
            } else {
                months.append((month, [item]))
            }
        }
        return months
    }

    private static func ahead(_ jamiyas: [Jamiya], _ lammahs: [Lammah], me uid: String,
                              now: Date, everyPayment: Bool) -> [HomeComingUp] {
        let today = BenahTime.startOfDay(now)
        let all = jamiyas.flatMap { dates(of: $0, me: uid, now: now, everyPayment: everyPayment) }
            + lammahs.compactMap { outing($0, me: uid) }
        return all.filter { $0.date >= today }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) } // the id keeps ties in the same order
    }

    private static func dates(of jamiya: Jamiya, me uid: String, now: Date, everyPayment: Bool) -> [HomeComingUp] {
        func item(_ kind: Kind, round: Int, _ title: String, _ date: Date) -> HomeComingUp {
            HomeComingUp(id: "\(kind)-\(jamiya.id)-\(round)", kind: kind, module: .jamiya, groupId: jamiya.id,
                         title: title, detail: jamiya.name, date: date)
        }
        switch jamiya.listGroup(for: uid) {
        case .waiting:
            guard let start = jamiya.startDate else { return [] }
            return [item(.firstRound, round: 1, "First round", BenahTime.startOfDay(start))]
        case .active:
            let today = BenahTime.startOfDay(now)
            let rounds = (max(jamiya.currentRound, 1)...max(jamiya.memberCount, jamiya.currentRound, 1))
                .filter { jamiya.date(ofRound: $0) >= today }
            let toPay = rounds.filter { jamiya.stillToPay(uid, round: $0, now: now) }
            var found = (everyPayment ? toPay : Array(toPay.prefix(1))).map { round in
                item(.payment, round: round, "Pay \(jamiya.monthlyContribution.short)", jamiya.date(ofRound: round))
            }
            if let round = rounds.first(where: { jamiya.recipient(ofRound: $0) == uid }) {
                found.append(item(.turn, round: round, "Your turn, \(jamiya.shownPayout.short)", jamiya.date(ofRound: round)))
            }
            return found
        case .invitation, .completed:
            return []
        }
    }

    private static func outing(_ lammah: Lammah, me uid: String) -> HomeComingUp? {
        guard lammah.stage == .confirmed, !lammah.isOver, lammah.listGroup(for: uid) != .invitation,
              let date = lammah.confirmedDate else { return nil }
        let day = BenahTime.startOfDay(date)
        // The date alone is midnight; the start time comes from the chosen parts of the day.
        let hour = lammah.confirmedParts.flatMap { $0.isTimeSet ? $0.min()?.startHour : nil }
        let start = hour.map { day.addingTimeInterval(Double($0) * 3600) }
        let format = Date.FormatStyle.dateTime.weekday(.wide)
        let detail = start.map { $0.formatted(format.hour().minute().inBahrain) }
            ?? day.formatted(format.inBahrain)
        return HomeComingUp(id: "outing-\(lammah.id)", kind: .outing, module: .lammah, groupId: lammah.id,
                            title: lammah.title, detail: detail, date: start ?? day)
    }
}

private extension Jamiya {
    /// Not my own round, and nothing sent for it yet (a round can be paid early).
    func stillToPay(_ uid: String, round: Int, now: Date) -> Bool {
        guard recipient(ofRound: round) != uid else { return false }
        if round == currentRound { return needsToPay(uid, now: now) }
        return !(payments ?? [:]).values.contains {
            $0.round == round && $0.memberId == uid && ($0.status == .sent || $0.status == .confirmed)
        }
    }
}
