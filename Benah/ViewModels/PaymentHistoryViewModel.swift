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
    /// Sent, received, or both (nil).
    var directionFilter: PaymentDirection?
    private(set) var history = PaymentHistory(records: [])
    private(set) var isLoading = true
    private(set) var errorMessage: String?
    /// Group names by group id ("Family circle"), so each payment can say which group it was for.
    private(set) var groupNames: [String: String] = [:]
    /// Who a Jam'iya payment went to, by payment id, and who hosts each Qattah, by Qattah id.
    private(set) var receiverOfPayment: [String: String] = [:]
    private(set) var hostOfQattah: [String: String] = [:]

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

    /// The grey placeholders show only the first time, while the payments are fetched.
    /// Pulling down to refresh, or coming back to the screen, keeps what is already shown.
    private var hasLoaded = false

    func load() async {
        guard let uid = session.userId else { return }
        if !hasLoaded { isLoading = true }
        errorMessage = nil
        var records: [PaymentRecord] = []
        var received: [PaymentRecord] = []
        do {
            // All lists are fetched at the same time.
            async let saved = session.store.list(PaymentRecord.self, in: FirestorePath.payments,
                                                 whereField: "payerId", equals: uid)
            async let jamiyas = session.store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                                   whereArray: "memberIds", contains: uid)
            // Qattah payments I answered as the host (including cash I marked). If this one
            // can't be read, the rest of the history still shows.
            async let hosted: [PaymentRecord] = (try? await session.store.list(
                PaymentRecord.self, in: FirestorePath.payments, whereField: "recordedBy", equals: uid)) ?? []
            let mine = try await jamiyas
            records = try await saved + mine.flatMap { Self.records(from: $0, payer: uid) }
            // Failed: marked as paid by mistake, so I never got it.
            received = await hosted.filter { $0.payerId != uid && $0.module == .qattah && $0.status == .succeeded }
                + mine.flatMap { Self.receivedRecords(from: $0, receiver: uid) }
            var receivers: [String: String] = [:]
            for jamiya in mine {
                for payment in (jamiya.payments ?? [:]).values { receivers[payment.id] = payment.receiverId }
            }
            receiverOfPayment = receivers
            history = PaymentHistory(records: records, received: received)
            hasLoaded = true
        } catch {
            errorMessage = "Couldn't load your payments. Check your connection and try again."
        }
        // The list shows now. The group names ("Family circle") fill in a moment later,
        // so the placeholders never wait for them.
        isLoading = false
        await loadGroupNames(for: records + received)
        // Not after a failed load: an empty history would look like nothing was spent.
        if errorMessage == nil { await SpendingLimitAlert.check(history: history, session: session) }
    }
    
    /// Jam'iya payments live on the Jam'iya itself, so the history always shows their latest answer.
    nonisolated static func records(from jamiya: Jamiya, payer uid: String) -> [PaymentRecord] {
        (jamiya.payments ?? [:]).values.filter {
            $0.payerId == uid && $0.kind != .forgiven && !PaymentHistory.wasTakenBack($0, in: jamiya)
        }.map { payment in
            let status: PaymentRecord.Status = switch payment.status {
            case .sent: .processing
            case .confirmed: .succeeded
            case .rejected: .failed
            }
            return PaymentRecord(id: payment.id, payerId: uid, amount: jamiya.monthlyContribution, method: payment.method.record,
                                 module: .jamiya, groupId: jamiya.id, round: payment.round, status: status,
                                 createdAt: payment.sentAt)
        }
    }

    /// Jam'iya payments I received (a member paid me in the app, or I marked their cash as received).
    nonisolated static func receivedRecords(from jamiya: Jamiya, receiver uid: String) -> [PaymentRecord] {
        (jamiya.payments ?? [:]).values
            .filter { $0.receiverId == uid && $0.payerId != uid && $0.status == .confirmed && $0.kind != .forgiven }
            .map { payment in
                PaymentRecord(id: payment.id, payerId: payment.payerId, amount: jamiya.monthlyContribution,
                              method: payment.method.record, module: .jamiya, groupId: jamiya.id, round: payment.round,
                              status: .succeeded, createdAt: payment.answeredAt ?? payment.sentAt, recordedBy: uid)
            }
    }

    /// The other person in a payment: who got my money, or who paid me. nil if it isn't known.
    func counterpartId(of entry: PaymentEntry) -> String? {
        let record = entry.record
        if entry.direction == .received { return record.payerId }
        switch record.module {
        case .jamiya: return receiverOfPayment[record.id]
        case .qattah: return hostOfQattah[record.groupId] ?? record.recordedBy
        case .lammah: return nil
        }
    }

    /// Looks up each group once, so a payment can say "Family circle" and not only "Jam'iya".
    private func loadGroupNames(for records: [PaymentRecord]) async {
        var firstOfEach: [PaymentRecord] = []
        var seen = Set<String>()
        for record in records where seen.insert(record.groupId).inserted { firstOfEach.append(record) }
        // One look-up per group, all at the same time (they used to run one after another).
        var names: [String: String] = [:]
        var hosts: [String: String] = [:]
        await withTaskGroup(of: (String, String?, String?).self) { group in
            for record in firstOfEach {
                group.addTask {
                    let found = await self.group(for: record)
                    return (record.groupId, found.name, found.hostId)
                }
            }
            for await (id, name, hostId) in group {
                if let name { names[id] = name }
                if let hostId { hosts[id] = hostId }
            }
        }
        groupNames = names
        hostOfQattah = hosts
    }

    /// The group's name (and the Qattah host), or nil if it was deleted or can't be read;
    /// the row then shows the module name.
    private func group(for record: PaymentRecord) async -> (name: String?, hostId: String?) {
        let store = session.store
        switch record.module {
        case .jamiya:
            return ((try? await store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(record.groupId)"))?.name, nil)
        case .qattah:
            let qattah = try? await store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(record.groupId)")
            return (qattah?.title, qattah?.hostId)
        case .lammah:
            return (nil, nil)
        }
    }
}
