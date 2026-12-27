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
    /// Group names by group id ("Family circle"), so each payment can say which group it was for.
    private(set) var groupNames: [String: String] = [:]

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
            let saved = try await session.store.list(PaymentRecord.self, in: FirestorePath.payments,
                                                     whereField: "payerId", equals: uid)
            let jamiyas = try await session.store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                                       whereArray: "memberIds", contains: uid)
            let records = saved + jamiyas.flatMap { Self.records(from: $0, payer: uid) }
            history = PaymentHistory(records: records)
            await loadGroupNames(for: records)
        } catch {
            errorMessage = "Couldn't load your payments. Check your connection and try again."
        }
        isLoading = false
        await SpendingLimitAlert.check(history: history, session: session)
    }
    
    /// Jam'iya payments live on the Jam'iya itself, so the history always shows their latest answer.
    nonisolated static func records(from jamiya: Jamiya, payer uid: String) -> [PaymentRecord] {
        (jamiya.payments ?? [:]).values.filter { $0.payerId == uid && $0.kind != .forgiven }.map { payment in
            let method: PaymentRecord.Method = switch payment.method {
            case .benefitPay: .benefitPay
            case .bankTransfer: .bankTransfer
            case .cash: .cash
            }
            let status: PaymentRecord.Status = switch payment.status {
            case .sent: .processing
            case .confirmed: .succeeded
            case .rejected: .failed
            }
            return PaymentRecord(id: payment.id, payerId: uid, amount: jamiya.monthlyContribution, method: method,
                                 module: .jamiya, groupId: jamiya.id, round: payment.round, status: status,
                                 createdAt: payment.sentAt)
        }
    }

    /// Looks up each group once, so a payment can say "Family circle" and not only "Jam'iya".
    private func loadGroupNames(for records: [PaymentRecord]) async {
        var names: [String: String] = [:]
        var seen = Set<String>()
        for record in records where seen.insert(record.groupId).inserted {
            names[record.groupId] = await groupName(for: record)
        }
        groupNames = names
    }

    /// nil if the group was deleted or can't be read; the row then shows the module name.
    private func groupName(for record: PaymentRecord) async -> String? {
        let store = session.store
        switch record.module {
        case .jamiya:
            return (try? await store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(record.groupId)"))?.name
        case .qattah:
            return (try? await store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(record.groupId)"))?.title
        case .lammah:
            return (try? await store.get(Lammah.self, at: "\(FirestorePath.lammahs)/\(record.groupId)"))?.title
        }
    }
}
