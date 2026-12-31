// ReportedPaymentSection.swift
// "The payment" in AdminReportDetailView: a report that was opened from a Jam'iya payment.
//
// Only the admin who took the report sees it, with its reference and screenshot (the security
// rules check the report too). While the receiver hasn't answered, that admin can answer
// instead of them. They can also change a wrong answer, once (31 Dec): "didn't receive" to
// received, and a payment marked as paid by mistake to not paid (see Jamiya.canMark).

import SwiftUI

struct ReportedPaymentSection: View {
    let report: Report
    @Binding var group: AdminGroup?
    /// The group's people, to know who can be warned or restricted.
    let members: [AppUser]
    /// The decision is saved, and what comes next: nothing, a warning or a restriction.
    let onDecided: @MainActor (PaymentDecision, Report.Outcome) async -> Void

    @Environment(AppSession.self) private var session
    @State private var proof: JamiyaPaymentProof?
    @State private var proofFailed = false
    @State private var isWorking = false
    @State private var problem: String?

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var jamiya: Jamiya? { Self.jamiya(in: group) }
    private var image: UIImage? {
        proof?.imageBase64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
    }

    private static func jamiya(in group: AdminGroup?) -> Jamiya? {
        if case .jamiya(let jamiya) = group?.source { jamiya } else { nil }
    }

    /// Why there is no button to change this payment.
    static func whyNoDecision(_ payment: JamiyaPayment, in jamiya: Jamiya, report: Report, receiver: String, payer: String,
                              admin: String?) -> String {
        guard let admin, report.handlerId == admin else { return "Take the report to decide this payment." }
        if [jamiya.hostId, payment.payerId, payment.receiverId, payment.memberId].contains(admin) {
            return "You're part of this payment or host this Jam'iya, so another admin has to decide. Give the report back."
        }
        if jamiya.decidedByBenah(payment) { return "Benah's team already decided this payment. It can't be changed again." }
        if !report.isLinkedToPayment {
            return "This person reported this payment before. Decide it from their earlier report, if it's still open."
        }
        if jamiya.newerPayment(than: payment) != nil {
            return "Something newer was recorded for this round, so this one can't be changed. If the new payment is wrong too, it needs its own report."
        }
        return payment.status == .confirmed
            ? "\(receiver) confirmed it, so it counts as paid. Only \(receiver) can report that it was a mistake. You can close the report with No action needed."
            : "There's nothing to decide about this payment."
    }

    /// Whether the admin who took this report can mark its payment as received, or as not received.
    static func canMark(_ report: Report, received: Bool, in group: AdminGroup?, admin: String?) -> Bool {
        guard let admin, report.handlerId == admin, report.status == .open, report.isLinkedToPayment,
              let jamiya = jamiya(in: group), let payment = report.paymentId.flatMap({ jamiya.payments?[$0] }) else { return false }
        return jamiya.canMark(payment, received: received, admin: admin, reporter: report.reporterId)
    }

    /// It has no answer yet, so this admin must give one before closing the report. Only through
    /// the payment's own report, and never by an admin who is part of it.
    static func canDecide(_ report: Report, in group: AdminGroup?, admin: String?) -> Bool {
        guard let admin, report.handlerId == admin, report.status == .open, report.isLinkedToPayment,
              let jamiya = jamiya(in: group), let payment = report.paymentId.flatMap({ jamiya.payments?[$0] }) else { return false }
        return jamiya.canDecide(payment, admin: admin)
    }

    var body: some View {
        if let id = report.paymentId, let jamiya {
            Section {
                if let payment = jamiya.payments?[id] {
                    details(payment, in: jamiya)
                } else {
                    quiet("This payment isn't there any more.")
                }
            } header: {
                Text("The payment")
            }
        }
    }

    @ViewBuilder private func details(_ payment: JamiyaPayment, in jamiya: Jamiya) -> some View {
        let receiver = names.name(payment.receiverId)
        VStack(alignment: .leading, spacing: 2) {
            Text("\(names.name(payment.payerId)) to \(names.name(payment.receiverId))")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(status(of: payment, in: jamiya))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: payment.id) {
            await names.load([payment.payerId, payment.receiverId, payment.memberId], from: session.store)
            await loadProof(payment, in: jamiya.id)
        }
        InfoRow(label: "Round", value: "\(payment.round)")
        if payment.kind == .cover { InfoRow(label: "Covers", value: names.name(payment.memberId)) }
        if payment.kind == .repayment { InfoRow(label: "For", value: "A debt") }
        InfoRow(label: "Amount", value: jamiya.monthlyContribution.formatted())
        InfoRow(label: "Paid by", value: payment.method.title, method: payment.method)
        if let reference = proof?.reference, !reference.isEmpty { InfoRow(label: "Reference", value: reference) }
        InfoRow(label: "Sent", value: payment.sentAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))

        if let image {
            PaymentScreenshotButton(image: image)
        } else if !payment.hasProof || proof != nil {
            quiet("No screenshot was added.")
        } else if !report.isLinkedToPayment {
            quiet("This person reported this payment before. The screenshot is in their first report.")
        } else if proofFailed {
            quiet("Couldn't load the screenshot.")
            Button("Try again") { Task { await loadProof(payment, in: jamiya.id) } }
        } else {
            SkeletonBlock(height: 200, cornerRadius: Radius.md).adminSkeletonLabel()
        }

        // Recorded again after "not received" (29 Dec, Sarah): the report shows it, and once
        // it's confirmed the admin knows it's sorted and can close the report.
        if let again = Self.recordedAgain(after: payment, in: jamiya) {
            let ok = again.status == .confirmed
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ok ? "Recorded again and received"
                         : again.status == .rejected ? "Recorded again, and not received again" : "Recorded again, waiting for an answer")
                        .benahFont(.bodyMStrong)
                    Text(ok ? "\(names.name(again.answeredBy ?? again.receiverId)) confirmed it on \((again.answeredAt ?? again.sentAt).formatted(.dateTime.day().month(.abbreviated))). It's sorted: you can close the report with No action needed."
                            : "\(names.name(again.payerId)) recorded it again on \(again.sentAt.formatted(.dateTime.day().month(.abbreviated))).")
                        .benahFont(.caption)
                }
            } icon: {
                Image(systemName: ok ? "checkmark.circle.fill" : "arrow.clockwise.circle")
            }
            .foregroundStyle(ok ? Color.benah.success : Color.benah.textPrimary)
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ok ? Color.benah.successTint : Color.benah.bgSunken,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        let canReceive = Self.canMark(report, received: true, in: group, admin: myId)
        let canRefuse = Self.canMark(report, received: false, in: group, admin: myId)
        let payer = names.name(payment.payerId)
        if canReceive || canRefuse {
            let undoesPaid = payment.status == .confirmed
            let decision = { (received: Bool) in
                PaymentDecision(received: received, undoesPaid: undoesPaid, wasRefused: payment.status == .rejected,
                                payerId: payment.payerId, receiverId: payment.receiverId)
            }
            PaymentDecisionButtons(
                question: undoesPaid ? "Was it marked as paid by mistake?" : "Did \(receiver) receive it?",
                hint: Self.hint(payment, receiver),
                canReceive: canReceive, canRefuse: canRefuse, undoesPaid: undoesPaid,
                refuseMessage: undoesPaid ? "\(payer) will have to pay and record it again." : "\(payer) will be asked to check it and record it again.",
                isWorking: isWorking, problem: problem,
                person: { Self.person(for: decision($0), in: members) },
                decide: { received, next in
                    let answer = decision(received)
                    Task { await decide(answer, next: next) }
                })
        } else if jamiya.decidedByBenah(payment) {
            PaymentDecisionResult(received: payment.status == .confirmed, isOpen: report.status == .open)
        } else if report.status == .open {
            if let problem { quiet(problem) }
            // Says why there are no buttons, every time (31 Dec, Sarah).
            quiet(Self.whyNoDecision(payment, in: jamiya, report: report, receiver: receiver, payer: payer, admin: myId))
        }
    }

    /// Who a warning or restriction would be for. Admins and deleted accounts can't get one.
    static func person(for decision: PaymentDecision, in members: [AppUser]) -> (name: String, why: String)? {
        members.first { $0.id == decision.personId && $0.role != .admin }
            .map { (name: $0.fullName, why: decision.why) }
    }

    private static func hint(_ payment: JamiyaPayment, _ receiver: String) -> String {
        switch payment.status {
        case .sent: "\(receiver) hasn't answered. Check the payment above, then choose."
        case .rejected: "\(receiver) said it didn't arrive. Check the payment above, then choose."
        case .confirmed: "\(receiver) confirmed this payment and now reports it."
        }
    }

    /// The newest payment for the same thing (same payer, receiver, round and kind) sent after
    /// the reported one, if there is one.
    static func recordedAgain(after payment: JamiyaPayment, in jamiya: Jamiya) -> JamiyaPayment? {
        (jamiya.payments ?? [:]).values
            .filter { $0.id != payment.id && $0.payerId == payment.payerId && $0.receiverId == payment.receiverId
                      && $0.round == payment.round && $0.kind == payment.kind && $0.sentAt > payment.sentAt }
            .max { $0.sentAt < $1.sentAt }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.benah.textSecondary)
    }

    private func status(of payment: JamiyaPayment, in jamiya: Jamiya) -> String {
        let receiver = names.name(payment.receiverId)
        if jamiya.decidedByBenah(payment) {
            return "Benah's team decided it \(payment.status == .confirmed ? "was" : "wasn't") received"
        }
        return switch payment.status {
        case .sent: "\(receiver) hasn't answered yet"
        case .confirmed: "\(names.name(payment.answeredBy ?? payment.receiverId)) said it was received"
        case .rejected: "\(names.name(payment.answeredBy ?? payment.receiverId)) said it wasn't received"
        }
    }

    private func loadProof(_ payment: JamiyaPayment, in jamiyaId: String) async {
        guard payment.hasProof, proof == nil, report.isLinkedToPayment else { return }
        proofFailed = false
        do {
            proof = try await session.store.get(JamiyaPaymentProof.self, at: FirestorePath.paymentProof(jamiyaId, payment.id))
            proofFailed = proof == nil
        } catch {
            if !Task.isCancelled { proofFailed = true }
        }
    }

    private func decide(_ decision: PaymentDecision, next: Report.Outcome) async {
        guard !isWorking, let service = session.adminService else { return }
        isWorking = true
        problem = nil
        defer { isWorking = false }
        do {
            let saved = AdminGroup(source: .jamiya(try await service.decide(report, received: decision.received)))
            // Closes the report, or opens the warning or restriction. Then the payment shows its new answer.
            await onDecided(decision, next)
            group = saved
        } catch {
            problem = PaymentDecisionButtons.problemText(error)
            if let latest = await service.group(for: report) { group = latest }
        }
    }
}
