// QattahPaidPersonView.swift
// The host taps someone who has paid: their payment (or payments), as in Jam'iya, and a way to
// report one they marked as paid by mistake (31 Dec, Sarah). Only the host opens it.

import SwiftUI

struct QattahPaidPersonView: View {
    let viewModel: QattahDetailViewModel
    let personId: String
    let onDone: () -> Void
    let onReport: (PaymentRecord) -> Void

    @Environment(AppSession.self) private var session
    @State private var receipts: [PaymentRecord]?
    @State private var proofs: [String: QattahPaymentProof] = [:]
    @State private var failed = false
    @State private var isPreparing = false
    @State private var couldntPrepare = false

    private var name: String { viewModel.name(for: personId) }
    /// Loads again when what they've paid changes (an admin can take a payment back).
    private var paid: Money { viewModel.qattah?.paid[personId] ?? .zero }
    /// Just marked as paid: its receipt is on its way.
    private var isSaving: Bool { viewModel.isSavingReceipt(for: personId) }
    private struct Reload: Equatable { let paid: Money; let isSaving: Bool }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: name.initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("Paid you")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        // Not when they still owe part of their share.
                        if let qattah = viewModel.qattah, qattah.isCollection || qattah.hasPaid(personId) {
                            StatusBadge(qattah.isCollection ? "Gave" : "Paid", tone: .success)
                        }
                    }
                    .benahCard()

                    if let receipts {
                        ForEach(receipts) { payment($0) }
                        let missing = viewModel.qattah?.paidWithoutReceipt(personId, receipts: receipts) ?? .zero
                        if missing > .zero {
                            if isSaving { SkeletonBlock(height: 120, cornerRadius: Radius.lg) } else { withoutReceipt(missing) }
                        }
                    } else if failed {
                        Button("Couldn't load their payments. Try again") { Task { await load() } }
                            .buttonStyle(.benah(.secondary))
                    } else {
                        SkeletonBlock(height: 120, cornerRadius: Radius.lg)
                    }
                }
                .padding(Space.s20)
            }
            .setsSheetHeight()
            .benahScreenBackground()
            .navigationTitle("Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { onDone() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .task(id: Reload(paid: paid, isSaving: isSaving)) { await load() }
        }
        .fittedSheet()
    }

    @ViewBuilder private func payment(_ receipt: PaymentRecord) -> some View {
        let proof = proofs[receipt.id]
        VStack(spacing: Space.s12) {
            InfoRow(label: "Amount", value: receipt.amount.formatted())
            InfoRow(label: "Paid by", value: receipt.method.title)
            if let reference = proof?.reference, !reference.isEmpty { InfoRow(label: "Reference", value: reference) }
            InfoRow(label: "Received", value: receipt.createdAt.formatted(
                Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))
        }
        .benahCard()
        if let image = proof?.imageBase64.flatMap({ Data(base64Encoded: $0) }).flatMap(UIImage.init(data:)) {
            PaymentScreenshotButton(image: image)
        }
        if viewModel.canReport(receipt) {
            note("Marked it as paid by mistake? Report it, and Benah's team can change it to not paid.")
            Button("Report a problem") { onReport(receipt) }
                .buttonStyle(.benah(.tertiary))
                .needsConnection()
        } else {
            note("Benah's team decided this payment, so it can't be changed again. If something is still wrong, ask in Profile, under Q&A.")
        }
    }

    /// They count as paid, but the receipt was never saved: it can still be reported (31 Dec, Sarah).
    @ViewBuilder private func withoutReceipt(_ amount: Money) -> some View {
        VStack(spacing: Space.s12) {
            InfoRow(label: "Amount", value: amount.formatted())
            InfoRow(label: "Paid by", value: "Marked as paid")
        }
        .benahCard()
        note("This one has no saved receipt. Marked it as paid by mistake? You can still report it: its receipt is saved first, so Benah's team can change it to not paid.")
        if couldntPrepare {
            Text("Couldn't open the report. Check your connection and try again. If it keeps happening, use the ⋯ menu, then Report a problem.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.danger)
        }
        Button {
            Task {
                isPreparing = true
                couldntPrepare = false
                let receipt = await viewModel.receiptToReport(for: personId)
                isPreparing = false
                if let receipt { onReport(receipt) } else { couldntPrepare = true }
            }
        } label: {
            if isPreparing { ProgressView() } else { Text("Report a problem") }
        }
        .buttonStyle(.benah(.tertiary))
        .disabled(isPreparing)
        .needsConnection()
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        failed = false
        do {
            let found = try await viewModel.receipts(of: personId)
            receipts = found
            // Only a payment they recorded themselves has a reference and a screenshot.
            for receipt in found where proofs[receipt.id] == nil {
                guard let sent = viewModel.qattah?.payments?[receipt.id], sent.hasProof else { continue }
                proofs[receipt.id] = try? await QattahPaymentService(session: session).proof(of: sent, in: viewModel.qattahId)
            }
        } catch {
            if !Task.isCancelled { failed = receipts == nil }
        }
    }
}
