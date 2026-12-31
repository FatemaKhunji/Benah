// ReportedPaymentSection.swift
// "The payment" in AdminReportDetailView: a report that was opened from a Jam'iya payment.
//
// Only the admin who took the report sees it, with its reference and screenshot (the security
// rules check the report too). While the receiver hasn't answered, that admin can answer
// instead of them. Afterwards it's only to look at.

import SwiftUI

struct ReportedPaymentSection: View {
    let report: Report
    @Binding var group: AdminGroup?

    @Environment(AppSession.self) private var session
    @State private var proof: JamiyaPaymentProof?
    @State private var proofFailed = false
    @State private var asksReceived = false
    @State private var asksNotReceived = false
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

    /// Why "received / didn't receive" isn't offered (the admin decides only a payment nobody
    /// answered yet, through its first report).
    static func whyNoDecision(_ payment: JamiyaPayment, report: Report, receiver: String, payer: String,
                              handledByMe: Bool) -> String {
        if !handledByMe { return "Take the report to decide this payment." }
        switch payment.status {
        case .rejected:
            return "\(receiver) already said it wasn't received, so there's nothing for you to decide:"
                + " \(payer) was asked to record it again. Wait for that, or send a warning below."
        case .confirmed:
            return "\(receiver) already confirmed it, so it counts as paid. You can close the report with No action needed."
        case .sent:
            return "This is a second report about the same payment. Decide it from the first report about it."
        }
    }

    /// Only through the payment's own report, and never by an admin who is part of it.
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
            ProgressView().frame(maxWidth: .infinity)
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
        if let problem { quiet(problem) }
        if Self.canDecide(report, in: group, admin: myId) {
            Button("\(receiver) received it") { asksReceived = true }
                .disabled(isWorking)
                .alert("\(receiver) received it?", isPresented: $asksReceived) {
                    Button("Yes, received") { Task { await decide(true) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The payment will count as paid. Both of them are told. You can't undo this.")
                }
            Button("\(receiver) didn't receive it") { asksNotReceived = true }
                .disabled(isWorking)
                .alert("\(receiver) didn't receive it?", isPresented: $asksNotReceived) {
                    Button("Not received", role: .destructive) { Task { await decide(false) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(names.name(payment.payerId)) will be asked to check it and record it again. Both of them are told. You can't undo this.")
                }
        } else if payment.status == .sent, report.isLinkedToPayment {
            quiet("You're part of this payment or host this Jam'iya, so another admin has to decide. Give the report back.")
        } else if report.status == .open {
            // Says why there are no buttons, every time (31 Dec, Sarah).
            quiet(Self.whyNoDecision(payment, report: report, receiver: receiver, payer: names.name(payment.payerId),
                                     handledByMe: report.handlerId == myId))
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

    private func decide(_ received: Bool) async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            group = AdminGroup(source: .jamiya(try await service.decide(report, received: received)))
            problem = nil
        } catch {
            problem = (error as? AdminError)?.errorDescription ?? "Couldn't save your decision. Try again."
            if let latest = await service.group(for: report) { group = latest }
        }
    }
}
