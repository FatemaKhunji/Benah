// ReportedQattahPaymentSection.swift
// Sarah Aljannusani (30 Dec): "The payment" in AdminReportDetailView for a report opened from a
// Qattah payment, like the Jam'iya one (ReportedPaymentSection). Only the admin who took the
// report sees the reference and screenshot (the security rules check the report too).
// The host answers a Qattah payment; when they don't (or members disagree), the admin who took
// the report decides from the proof (31 Dec, Sarah), like a Jam'iya payment.

import SwiftUI

struct ReportedQattahPaymentSection: View {
    let report: Report
    @Binding var group: AdminGroup?

    @Environment(AppSession.self) private var session
    @State private var proof: QattahPaymentProof?
    @State private var proofFailed = false
    @State private var asksReceived = false
    @State private var asksNotReceived = false
    @State private var isWorking = false
    @State private var problem: String?

    private var names: MemberNames { MemberNames.shared }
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
                } else {
                    quiet("This payment isn't there any more.")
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
        let host = names.name(qattah.hostId)
        let mine = session.currentUser?.id
        if report.status == .open, report.handlerId == mine, report.isLinkedToPayment,
           let mine, AdminService.canDecide(payment, in: qattah, admin: mine) {
            Button("\(host) received it") { asksReceived = true }
                .disabled(isWorking)
                .alert("\(host) received it?", isPresented: $asksReceived) {
                    Button("Yes, received") { Task { await decide(true) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The payment will count as paid. Both of them are told. You can't undo this.")
                }
            Button("\(host) didn't receive it") { asksNotReceived = true }
                .disabled(isWorking)
                .alert("\(host) didn't receive it?", isPresented: $asksNotReceived) {
                    Button("Not received", role: .destructive) { Task { await decide(false) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(names.name(payment.payerId)) will be asked to check it and record it again. Both of them are told. You can't undo this.")
                }
        } else if payment.status == .sent, report.handlerId == mine, report.isLinkedToPayment {
            quiet("You're part of this payment or host this Qattah, so another admin has to decide. Give the report back.")
        } else if report.status == .open {
            // Says why there are no buttons, every time (31 Dec, Sarah).
            let payer = names.name(payment.payerId)
            quiet(report.handlerId != mine ? "Take the report to decide this payment."
                  : payment.status == .rejected ? "\(host) already said it wasn't received, so there's nothing for you to decide: \(payer) was asked to record it again."
                  : payment.status == .confirmed ? "\(host) already confirmed it, so it counts as paid. You can close the report with No action needed."
                  : "This is a second report about the same payment. Decide it from the first report about it.")
        }
    }

    private func decide(_ received: Bool) async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            group = AdminGroup(source: .qattah(try await service.decideQattah(report, received: received)))
            problem = nil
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
