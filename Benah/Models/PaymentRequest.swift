// PaymentRequest.swift
// Everything the payment screens need to know about ONE payment (tasks P1 and P2).
//
// The Jam'iya, Qattah and Lammah screens build a PaymentRequest and show the
// payment flow with it:
//
//   @State private var payment: PaymentRequest?
//   …
//   Button("Pay") {
//       payment = .jamiyaRound(jamiya, recipientName: "Ahmed Saleh")
//   }
//   .fullScreenCover(item: $payment) { PaymentFlowView(request: $0) }
//
// It is NOT saved in Firestore. What is saved is the PaymentRecord (ActivityModels.swift).
//
// 📘 Learning note: "static func" builders
// `PaymentRequest.jamiyaRound(...)` is a function that lives on the type itself and
// returns a ready-made value. It keeps the wording of every screen in one place.

import Foundation

struct PaymentRequest: Identifiable, Hashable, Sendable {
    /// Which group document gets updated once the payment succeeds.
    enum Target: Hashable, Sendable {
        /// Sets `paidThisRound[me] = true` on the Jam'iya.
        case jamiyaRound(jamiyaId: String, round: Int)
        /// Adds the amount to `paid[me]` on the Qattah.
        case qattahShare(qattahId: String)
        /// Lammah costs are recorded ONCE, in the Lammah's linked Qattah (if it has one).
        case lammahCosts(lammahId: String, linkedQattahId: String?)

        var groupId: String {
            switch self {
            case .jamiyaRound(let id, _), .qattahShare(let id), .lammahCosts(let id, _): id
            }
        }

        var round: Int? {
            if case .jamiyaRound(_, let round) = self { return round }
            return nil
        }
    }

    /// One row of the "Breakdown" card, e.g. "Service charge (5%)" · "BHD 0.333".
    struct Line: Identifiable, Hashable, Sendable {
        var id: String { label }
        let label: String
        let value: String

        static func money(_ label: String, _ amount: Money, deduction: Bool = false) -> Line {
            Line(label: label, value: deduction ? "− \(amount.formatted())" : amount.formatted())
        }
    }

    var id = UUID().uuidString
    var target: Target
    var module: Module
    /// Icon in the top card: the module icon, or `.receipt` for a scanned bill.
    var icon: BenahIcon
    /// "Family Circle · Round 1 contribution"
    var title: String
    /// Small text under the amount: "Due Sat 5 Dec 2026 · December payout goes to Ahmed Saleh"
    var detail: String
    var amount: Money
    var breakdown: [Line]
    /// "Paid to" on the receipt: "Family Circle · Round 1"
    var paidTo: String
    /// Text under "BHD 50.000 paid".
    var successMessage: String
    /// Name of the group, for "Back to Family Circle".
    var groupName: String
    /// Who gets an in-app notification ("Fatima Ahmed paid BHD 50.000"). The payer is skipped.
    var notifyUserIds: [String]
}

// MARK: - Builders (task P1: Jam'iya, task P2: receipt bill and Lammah costs)

extension PaymentRequest {
    /// The monthly contribution for the Jam'iya's current round.
    static func jamiyaRound(_ jamiya: Jamiya, recipientName: String?, dueDate: Date? = nil) -> PaymentRequest {
        let round = max(jamiya.currentRound, 1)
        let monthDate = roundDate(jamiya, round: round)
        let month = monthDate.formatted(.dateTime.month(.wide))
        let monthYear = monthDate.formatted(.dateTime.month(.wide).year())

        var detail: [String] = []
        // Without a start date we don't know the due date, so we leave it out.
        if let due = dueDate ?? (jamiya.startDate == nil ? nil : monthDate) {
            detail.append("Due \(PaymentFormat.day(due))")
        }
        if let recipientName { detail.append("\(month) payout goes to \(recipientName)") }

        var notify = [jamiya.hostId]
        if let recipient = jamiya.recipient(ofRound: round) { notify.append(recipient) }

        return PaymentRequest(
            target: .jamiyaRound(jamiyaId: jamiya.id, round: round),
            module: .jamiya,
            icon: .jamiya,
            title: "\(jamiya.name) · Round \(round) contribution",
            detail: detail.joined(separator: " · "),
            amount: jamiya.monthlyContribution,
            breakdown: [
                .money("Monthly contribution", jamiya.monthlyContribution),
                Line(label: "Round", value: "\(round) of \(jamiya.memberCount) · \(monthYear)"),
            ],
            paidTo: "\(jamiya.name) · Round \(round)",
            successMessage: "Your Round \(round) contribution to \(jamiya.name) is recorded.",
            groupName: jamiya.name,
            notifyUserIds: notify
        )
    }

    /// Your share of a Qattah. For a scanned receipt (kind `.itemised`) the breakdown shows
    /// your items plus the extras (service, discount, VAT) unless you pass your own `breakdown`.
    static func qattahShare(_ qattah: Qattah, payerId: String, hostName: String,
                            breakdown: [Line]? = nil) -> PaymentRequest {
        let share = qattah.shares[payerId] ?? .zero
        let amount = max(share - (qattah.paid[payerId] ?? .zero), .zero)
        let isReceipt = qattah.kind == .itemised

        var lines = breakdown ?? []
        if breakdown == nil {
            if isReceipt {
                let items = qattah.itemsTotal(for: payerId)
                lines.append(.money("Your items", items))
                let extras = share - items
                if extras != .zero {
                    lines.append(.money("Service, VAT & discount", Money(fils: abs(extras.fils)),
                                        deduction: extras < .zero))
                }
            } else {
                lines.append(.money("Your share", share))
            }
            if amount != share { lines.append(.money("Already paid", share - amount, deduction: true)) }
        }

        return PaymentRequest(
            target: .qattahShare(qattahId: qattah.id),
            module: .qattah,
            icon: isReceipt ? .receipt : .qattah,
            title: "\(qattah.title) · your share",
            detail: isReceipt ? "To \(hostName), who paid the bill" : "To \(hostName)",
            amount: amount,
            breakdown: lines,
            paidTo: "\(hostName) · \(qattah.title)",
            successMessage: "\(hostName) has been notified.",
            groupName: qattah.title,
            notifyUserIds: [qattah.hostId]
        )
    }

    /// Your household's share of a Lammah's costs, e.g.
    /// `[("1 adult × BHD 18.000", Money(dinars: 18)), ("2 children × BHD 9.000", Money(dinars: 18))]`.
    static func lammahCosts(_ lammah: Lammah, costs: [(label: String, amount: Money)],
                            deadline: Date? = nil) -> PaymentRequest {
        let total = costs.reduce(Money.zero) { $0 + $1.amount }
        var detail: [String] = []
        if lammah.linkedQattahId != nil { detail.append("Linked Qattah") }
        if let deadline { detail.append("deadline \(PaymentFormat.day(deadline))") }

        return PaymentRequest(
            target: .lammahCosts(lammahId: lammah.id, linkedQattahId: lammah.linkedQattahId),
            module: .lammah,
            icon: .lammah,
            title: "\(lammah.title) · your household share",
            detail: detail.joined(separator: " · "),
            amount: total,
            breakdown: costs.map { .money($0.label, $0.amount) },
            paidTo: "\(lammah.title) costs",
            successMessage: lammah.linkedQattahId == nil
                ? "Your payment is recorded in the Lammah."
                : "Recorded once in the linked Qattah and shown in the Lammah.",
            groupName: lammah.title,
            notifyUserIds: [lammah.hostId]
        )
    }

    /// The month a round's money is due: round 1 = start month, round 2 = the month after, …
    private static func roundDate(_ jamiya: Jamiya, round: Int) -> Date {
        let start = jamiya.startDate ?? .now
        return Calendar.current.date(byAdding: .month, value: round - 1, to: start) ?? start
    }
}

extension Qattah {
    /// Total of the receipt items this person claimed (shared items are divided).
    func itemsTotal(for userId: String) -> Money {
        items.reduce(.zero) { sum, item in
            guard item.claimedBy.contains(userId) else { return sum }
            let parts = item.lineTotal.split(into: item.claimedBy.count)
            let index = item.claimedBy.firstIndex(of: userId) ?? 0
            return sum + parts[index]
        }
    }
}

// MARK: - Payment methods (simulated)

extension PaymentRecord.Method {
    /// "Apple Pay", "BenefitPay", "Visa •••• 4821"
    var title: String {
        switch self {
        case .applePay: "Apple Pay"
        case .benefitPay: "BenefitPay"
        case .card: "Visa •••• 4821"
        }
    }

    var subtitle: String {
        switch self {
        case .applePay: "Pay with Face ID or Touch ID"
        case .benefitPay: "Pay from your BenefitPay wallet"
        case .card: "Debit card · Expires 09/29"
        }
    }

    /// Text placeholder for the brand logo (we may not use the real logos), or nil for the card icon.
    var logoText: String? {
        switch self {
        case .applePay: "Pay"
        case .benefitPay: "BP"
        case .card: nil
        }
    }
}

// MARK: - Formatting

enum PaymentFormat {
    /// "Sat 5 Dec 2026"
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// "Tue 1 Dec 2026, 8:14 pm"
    static func dayAndTime(_ date: Date) -> String {
        "\(day(date)), \(date.formatted(date: .omitted, time: .shortened))"
    }
}
