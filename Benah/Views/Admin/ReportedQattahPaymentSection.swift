// ReportedQattahPaymentSection.swift
// Sarah Aljannusani (30 Dec): "The payment" in AdminReportDetailView for a report opened from a
// Qattah payment, like the Jam'iya one (ReportedPaymentSection). Only the admin who took the
// report sees the reference and screenshot (the security rules check the report too).
// Only the host answers a Qattah payment, so here it's only to look at.

import SwiftUI

struct ReportedQattahPaymentSection: View {
    let report: Report
    let group: AdminGroup?

    @Environment(AppSession.self) private var session
    @State private var proof: QattahPaymentProof?
    @State private var proofFailed = false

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
        if payment.status == .sent {
            quiet("Only the host can say if it arrived. You can remind the host, warn, or restrict.")
        }
    }

    private func status(of payment: QattahPayment, in qattah: Qattah) -> String {
        let host = names.name(qattah.hostId)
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
