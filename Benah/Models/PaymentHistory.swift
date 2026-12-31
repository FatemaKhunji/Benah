// PaymentHistory.swift
// Works out totals from a list of payments: what was paid in a month, and later
// the split by module and the last 6 months. It only does the sums and never
// talks to Firebase.
//
// 📘 Learning note: why the sums live in their own struct
// Keeping the sums out of the screen means we can test them with fake payments,
// without Firebase or the Simulator. Months are worked out in Bahrain time
// (BenahTime.calendar), so a payment at 1:30 AM on 1 December counts as December
// even if the phone is set to another time zone.

import Foundation

/// One bar of the 6-month chart.
struct MonthTotal: Identifiable, Hashable {
    let monthStart: Date
    let total: Money
    var id: Date { monthStart }
}

/// One slice of the donut chart.
struct ModuleShare: Identifiable, Hashable {
    let module: Module
    let total: Money
    var id: Module { module }
}

/// Money I paid, or money that came to me.
enum PaymentDirection: String, CaseIterable, Sendable {
    case sent, received

    var title: String {
        switch self {
        case .sent: "Sent"
        case .received: "Received"
        }
    }
}

/// One line of Payment history: a payment and which way the money went.
struct PaymentEntry: Identifiable, Hashable, Sendable {
    let record: PaymentRecord
    let direction: PaymentDirection
    var id: String { "\(direction.rawValue)-\(record.id)" }
}

struct PaymentHistory {
    /// What I paid. Only these count in "Paid this month", the charts and the monthly limit.
    let records: [PaymentRecord]
    /// What others paid me (a Qattah host or a Jam'iya receiver). Shown in the list only.
    let received: [PaymentRecord]

    /// Lammah has no payments, so it never shows up here.
    static let payingModules: [Module] = [.jamiya, .qattah]

    init(records: [PaymentRecord], received: [PaymentRecord] = []) {
        self.records = records.filter { $0.module != .lammah && !Self.wasTakenBack($0) }
        self.received = received.filter { $0.module != .lammah && !Self.wasTakenBack($0) }
    }

    /// Qattah cash that was marked as paid by mistake: an admin accepted the report, so it never
    /// happened and isn't listed. (A Qattah receipt is saved as paid; only that makes it failed.)
    /// Transfers stay, as Failed: real money may have been sent.
    static func wasTakenBack(_ record: PaymentRecord) -> Bool {
        record.module == .qattah && record.method == .cash && record.status == .failed
    }

    /// The same for Jam'iya cash marked by swiping left. What's saved looks the same when an admin decides
    /// that cash the payer recorded never arrived, so that isn't listed either.
    /// When the receiver themselves says it didn't arrive, it stays as Failed.
    static func wasTakenBack(_ payment: JamiyaPayment, in jamiya: Jamiya) -> Bool {
        payment.method == .cash && payment.status == .rejected && jamiya.decidedByBenah(payment)
    }

    /// True when there is nothing to show, sent or received.
    var isEmpty: Bool { records.isEmpty && received.isEmpty }

    /// Midnight at the start of the Bahrain month that contains `date`.
    static func monthStart(of date: Date) -> Date {
        let parts = BenahTime.calendar.dateComponents([.year, .month], from: date)
        return BenahTime.calendar.date(from: parts)!
    }

    /// What was paid in that month, optionally for one module. Only succeeded payments count.
    private func paid(in month: Date, module: Module? = nil) -> Money {
        records
            .filter { $0.status == .succeeded }
            .filter { PaymentHistory.monthStart(of: $0.createdAt) == month }
            .filter { module == nil || $0.module == module }
            .reduce(Money.zero) { $0 + $1.amount }
    }

    func total(inMonthOf date: Date) -> Money {
        paid(in: PaymentHistory.monthStart(of: date))
    }

    /// How much went to each module that has payments in that month. Both, even if zero.
    func shares(inMonthOf date: Date) -> [ModuleShare] {
        let month = PaymentHistory.monthStart(of: date)
        return PaymentHistory.payingModules.map { ModuleShare(module: $0, total: paid(in: month, module: $0)) }
    }

    /// The last `count` months, oldest first, ending with the month of `date`.
    func monthTotals(endingAt date: Date, count: Int) -> [MonthTotal] {
        let thisMonth = PaymentHistory.monthStart(of: date)
        return (0..<count).reversed().map { monthsBack in
            let month = BenahTime.calendar.date(byAdding: .month, value: -monthsBack, to: thisMonth)!
            return MonthTotal(monthStart: month, total: paid(in: month))
        }
    }

    /// The payments of one month, newest first. A `nil` filter means "any".
    func payments(inMonthOf date: Date, module: Module?, status: PaymentRecord.Status?) -> [PaymentRecord] {
        let month = PaymentHistory.monthStart(of: date)
        return records
            .filter { PaymentHistory.monthStart(of: $0.createdAt) == month }
            .filter { module == nil || $0.module == module }
            .filter { status == nil || $0.status == status }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The month's list, sent and received together, newest first. A `nil` filter means "any".
    /// Received payments are always "Paid", so a status filter other than Paid hides them.
    func entries(inMonthOf date: Date, module: Module?, status: PaymentRecord.Status?,
                 direction: PaymentDirection?) -> [PaymentEntry] {
        let month = PaymentHistory.monthStart(of: date)
        let sent = direction == .received ? [] : records.map { PaymentEntry(record: $0, direction: .sent) }
        let got = direction == .sent ? [] : received.map { PaymentEntry(record: $0, direction: .received) }
        return (sent + got)
            .filter { PaymentHistory.monthStart(of: $0.record.createdAt) == month }
            .filter { module == nil || $0.record.module == module }
            .filter { status == nil || $0.record.status == status }
            .sorted { $0.record.createdAt > $1.record.createdAt }
    }
}
