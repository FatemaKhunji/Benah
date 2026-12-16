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

struct PaymentHistory {
    let records: [PaymentRecord]

    init(records: [PaymentRecord]) {
        self.records = records
    }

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

    /// How much went to each module in that month. Always all three, even if zero.
    func shares(inMonthOf date: Date) -> [ModuleShare] {
        let month = PaymentHistory.monthStart(of: date)
        return Module.allCases.map { ModuleShare(module: $0, total: paid(in: month, module: $0)) }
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
}
