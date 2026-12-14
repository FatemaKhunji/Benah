// PaymentHistoryViewModel.swift
// Data for Profile → Payment history: loads my payments and remembers which
// month and filters are selected. The screen only draws what this gives it.
//
// 📘 Learning note: why we filter on payerId
// The security rules only let you list payments where payerId is your own id,
// so the query asks for exactly that. Asking for everybody's payments would be
// refused by the server.

import Foundation
import Observation

@Observable
@MainActor
final class PaymentHistoryViewModel {
    var selectedMonth: Date = PaymentHistory.monthStart(of: .now)
    var moduleFilter: Module?
    var statusFilter: PaymentRecord.Status?
    private(set) var history = PaymentHistory(records: [])
    private(set) var isLoading = true
    private(set) var errorMessage: String?

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    /// The current month is the last one you can look at.
    var canShowNextMonth: Bool {
        selectedMonth < PaymentHistory.monthStart(of: .now)
    }

    var recentMonths: [Date] {
        let thisMonth = PaymentHistory.monthStart(of: .now)
        return (0..<12).map { BenahTime.calendar.date(byAdding: .month, value: -$0, to: thisMonth)! }
    }

    func selectMonth(_ month: Date) {
        selectedMonth = PaymentHistory.monthStart(of: month)
    }

    func showPreviousMonth() {
        move(by: -1)
    }

    func showNextMonth() {
        if canShowNextMonth { move(by: 1) }
    }

    private func move(by months: Int) {
        selectedMonth = BenahTime.calendar.date(byAdding: .month, value: months, to: selectedMonth) ?? selectedMonth
    }

    func load() async {
        guard let uid = session.userId else { return }
        isLoading = true
        errorMessage = nil
        do {
            let records = try await session.store.list(PaymentRecord.self, in: FirestorePath.payments,
                                                       whereField: "payerId", equals: uid)
            history = PaymentHistory(records: records)
        } catch {
            errorMessage = "Couldn't load your payments. Check your connection and try again."
        }
        isLoading = false
    }
}
