// ReportedQattahPaymentSection.swift
// Sarah Aljannusani (30 Dec): "The payment" in AdminReportDetailView for a report opened from a
// Qattah payment, like the Jam'iya one (ReportedPaymentSection). Only the admin who took the
// report sees the reference and screenshot (the security rules check the report too).
// The host answers a Qattah payment; when they don't (or members disagree), the admin who took
// the report decides from the proof (31 Dec, Sarah), like a Jam'iya payment. They can also change
// a wrong answer, once: see Qattah.canMark, and canMarkNotPaid for "Mark as paid" by mistake.

import SwiftUI

struct ReportedQattahPaymentSection: View {
    let report: Report
    @Binding var group: AdminGroup?

    @Environment(AppSession.self) private var session
    @State private var proof: QattahPaymentProof?
    /// The report is about "Mark as paid": the receipt saved with it.
    @State private var receipt: PaymentRecord?
    @State private var receiptState = ReceiptState.loading
    private enum ReceiptState { case loading, loaded, failed }
    @State private var proofFailed = false
    @State private var asksReceived = false
    @State private var asksNotReceived = false
    @State private var isWorking = false
    @State private var problem: String?

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var qattah: Qattah? {
        if case .qattah(let qattah) = group?.source { qattah } else { nil }
    }
    private var image: UIImage? {
        proof?.imageBase64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
    }

    var body: some View {
        if let id = report.paymentId, let qattah {
            Section {
                if let payment = qattah.payments?[id] {
                    details(payment, in: qattah)
                } else if let receipt, qattah.isMarkedByHost(receipt) {
                    markedPaid(receipt, in: qattah)
                } else {
                    switch receiptState {
                    case .loading: ProgressView().frame(maxWidth: .infinity).task { await loadReceipt(id) }
                    case .loaded: quiet("This payment isn't there any more.")
                    case .failed:
                        quiet("Couldn't load the payment.")
                        Button("Try again") { receiptState = .loading }
                    }
                }
            } header: {
                Text("The payment")
            }
        }
    }

    @ViewBuilder private func details(_ payment: QattahPayment, in qattah: Qattah) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(names.name(payment.payerId)) to \(names.name(qattah.hostId))")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(status(of: payment, in: qattah))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: payment.id) {
            await names.load([payment.payerId, qattah.hostId], from: session.store)
            await loadProof(payment, in: qattah.id)
        }
        InfoRow(label: "Amount", value: payment.amount.formatted())
        InfoRow(label: "Paid by", value: payment.method.title)
        if let reference = proof?.reference, !reference.isEmpty { InfoRow(label: "Reference", value: reference) }
        InfoRow(label: "Sent", value: payment.sentAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))

        if let image {
            PaymentScreenshotButton(image: image)
        } else if !payment.hasProof || proof != nil {
            quiet("No screenshot was added.")
        } else if !report.isLinkedToPayment {
            quiet("This person reported this payment before. The screenshot is in their first report.")
        } else if report.handlerId != session.currentUser?.id || report.status != .open {
            quiet("Take the report to see the screenshot.")
        } else if proofFailed {
            quiet("Couldn't load the screenshot.")
            Button("Try again") { Task { await loadProof(payment, in: qattah.id) } }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
        if let problem { quiet(problem) }
        let host = names.name(qattah.hostId), payer = names.name(payment.payerId)
        let canReceive = Self.canMark(report, received: true, in: group, admin: myId)
        let canRefuse = Self.canMark(report, received: false, in: group, admin: myId)
        if canReceive, payment.status == .rejected {
            quiet("\(host) said it didn't arrive. Check the proof above. If it did arrive, mark it as received. If not, close the report below. You can warn \(host) there too.")
        }
        if canRefuse, payment.status == .confirmed {
            quiet("\(host) confirmed this payment and now reports it. If it was a mistake, change it to not paid.")
        }
        if canReceive {
            Button("\(host) received it") { asksReceived = true }
                .disabled(isWorking)
                .alert("\(host) received it?", isPresented: $asksReceived) {
                    Button("Yes, received") { Task { await decide(true) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The payment will count as paid. Both of them are told. You can't undo this.")
                }
        }
        if canRefuse {
            if payment.status == .confirmed {
                notPaidButton(payer: payer)
            } else {
                Button("\(host) didn't receive it") { asksNotReceived = true }
                    .disabled(isWorking)
                    .alert("\(host) didn't receive it?", isPresented: $asksNotReceived) {
                        Button("Not received", role: .destructive) { Task { await decide(false) } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("\(payer) will be asked to check it and record it again. Both of them are told. You can't undo this.")
                    }
            }
        }
        if !canReceive, !canRefuse, report.status == .open {
            // Says why there are no buttons, every time (31 Dec, Sarah).
            quiet(Self.whyNoDecision(payment, in: qattah, report: report, host: host, admin: myId))
        }
    }

    /// "Mark as paid" by the host: there is no payment to answer, only its cash receipt.
    @ViewBuilder private func markedPaid(_ receipt: PaymentRecord, in qattah: Qattah) -> some View {
        let host = names.name(qattah.hostId), payer = names.name(receipt.payerId)
        VStack(alignment: .leading, spacing: 2) {
            Text("\(payer) to \(host)")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(receipt.status == .failed ? "Benah's team changed it to not paid" : "\(host) marked it as paid")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: receipt.id) { await names.load([receipt.payerId, qattah.hostId], from: session.store) }
        InfoRow(label: "Amount", value: receipt.amount.formatted())
        InfoRow(label: "Paid by", value: receipt.method.title)
        InfoRow(label: "Marked", value: receipt.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))
        if let problem { quiet(problem) }
        if report.status == .open {
            if let myId, report.handlerId == myId, report.isLinkedToPayment,
               qattah.canMarkNotPaid(receipt, admin: myId, reporter: report.reporterId) {
                quiet("\(host) marked this as paid and now reports it. If it was a mistake, change it to not paid.")
                notPaidButton(payer: payer)
            } else if receipt.status == .succeeded {
                quiet([qattah.hostId, receipt.payerId].contains(myId ?? "")
                      ? "You're part of this payment or host this Qattah, so another admin has to decide. Give the report back."
                      : "This payment can't be changed to not paid from this report.")
            }
        }
    }

    private func notPaidButton(payer: String) -> some View {
        Button("Change to not paid") { asksNotReceived = true }
            .disabled(isWorking)
            .alert("Change to not paid?", isPresented: $asksNotReceived) {
                Button("Not paid", role: .destructive) { Task { await decide(false) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(payer) will have to pay and record it again. If the Qattah closed because everyone had paid, it opens again. Both of them are told. You can't undo this.")
            }
    }

    /// Whether the admin who took this report can mark its payment as received, or as not received.
    static func canMark(_ report: Report, received: Bool, in group: AdminGroup?, admin: String?) -> Bool {
        guard let admin, report.handlerId == admin, report.status == .open, report.isLinkedToPayment,
              case .qattah(let qattah) = group?.source,
              let payment = report.paymentId.flatMap({ qattah.payments?[$0] }) else { return false }
        return qattah.canMark(payment, received: received, admin: admin, reporter: report.reporterId)
    }

    /// It has no answer yet, so this admin must give one before closing the report.
    static func canDecide(_ report: Report, in group: AdminGroup?, admin: String?) -> Bool {
        guard case .qattah(let qattah) = group?.source,
              let payment = report.paymentId.flatMap({ qattah.payments?[$0] }), payment.status == .sent else { return false }
        return canMark(report, received: true, in: group, admin: admin)
    }

    /// Why there is no button to change this payment.
    static func whyNoDecision(_ payment: QattahPayment, in qattah: Qattah, report: Report, host: String, admin: String?) -> String {
        guard let admin, report.handlerId == admin else { return "Take the report to decide this payment." }
        if [qattah.hostId, payment.payerId].contains(admin) {
            return "You're part of this payment or host this Qattah, so another admin has to decide. Give the report back."
        }
        if qattah.decidedByBenah(payment) { return "Benah's team already decided this payment. It can't be changed again." }
        if !report.isLinkedToPayment {
            return "This person reported this payment before. Decide it from their earlier report, if it's still open."
        }
        if payment.status == .rejected {
            return qattah.newerPayment(than: payment) != nil
                ? "They recorded a newer payment since, so this one can't be changed. If the new one is wrong too, it needs its own report."
                : "They already paid what they owe, so this one can't count too. You can close the report with No action needed."
        }
        return report.reporterId == qattah.hostId
            ? "This can't be changed to not paid: less than this amount counts as paid now."
            : "\(host) confirmed it, so it counts as paid. Only \(host) can report that it was a mistake. You can close the report with No action needed."
    }

    private func decide(_ received: Bool) async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            group = AdminGroup(source: .qattah(try await service.decideQattah(report, received: received)))
            problem = nil
            if receipt != nil { receipt?.status = .failed }
        } catch {
            problem = (error as? AdminError)?.errorDescription ?? "Couldn't save your decision. Try again."
            if let latest = await service.group(for: report) { group = latest }
        }
    }

    private func status(of payment: QattahPayment, in qattah: Qattah) -> String {
        let host = names.name(qattah.hostId)
        if let by = payment.answeredBy, by != qattah.hostId {
            return "Benah's team decided it \(payment.status == .confirmed ? "was" : "wasn't") received"
        }
        return switch payment.status {
        case .sent: "\(host) hasn't answered yet"
        case .confirmed: "\(host) said it was received"
        case .rejected: "\(host) said it wasn't received"
        }
    }

    private func loadReceipt(_ id: String) async {
        do {
            receipt = try await session.store.get(PaymentRecord.self, at: "\(FirestorePath.payments)/\(id)")
            receiptState = .loaded
        } catch {
            if !Task.isCancelled { receiptState = .failed }
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.benah.textSecondary)
    }

    private func loadProof(_ payment: QattahPayment, in qattahId: String) async {
        guard payment.hasProof, proof == nil, report.isLinkedToPayment,
              report.handlerId == session.currentUser?.id, report.status == .open else { return }
        proofFailed = false
        do {
            proof = try await session.store.get(QattahPaymentProof.self, at: FirestorePath.qattahPaymentProof(qattahId, payment.id))
            proofFailed = proof == nil
        } catch {
            if !Task.isCancelled { proofFailed = true }
        }
    }
}
