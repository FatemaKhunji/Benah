// QattahPaymentCheckView.swift
// The host checks a payment a member recorded in a Qattah, like a Jam'iya payment: who says
// they paid, how, the reference and screenshot, and two buttons: "I received it" (it then
// counts) or "I didn't receive it" (the member is asked to check it and record it again).
//
// 📘 Learning note: loading a proof on demand
// The reference and screenshot are saved apart from the Qattah (only the payer and the host
// may read them), so this screen reads them when it opens, not with the Qattah.

import SwiftUI

struct QattahPaymentCheckView: View {
    let viewModel: QattahDetailViewModel
    let payment: QattahPayment
    let onDone: () -> Void
    /// The host reports this payment (e.g. a fake screenshot), 30 Dec, Sarah.
    var onReport: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var proof: QattahPaymentProof?
    @State private var proofFailed = false
    @State private var confirmReceipt = false
    @State private var confirmRejection = false
    @State private var busy = false

    private var payerName: String { viewModel.name(for: payment.payerId) }
    private var firstName: String { payerName.split(separator: " ").first.map(String.init) ?? payerName }
    private var image: UIImage? {
        proof?.imageBase64.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:))
    }

    /// The payment as it is now: Benah's team can answer it while this is open.
    private var teamAnswer: QattahPayment.Status? {
        guard let qattah = viewModel.qattah, let live = qattah.payments?[payment.id], qattah.decidedByBenah(live) else { return nil }
        return live.status
    }

    var body: some View {
        content.onChange(of: teamAnswer) { _, status in
            guard let status else { return }
            toasts.show(status == .confirmed ? "Benah's team decided you received it" : "Benah's team decided it didn't arrive")
            onDone()
        }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: payerName.initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(payerName)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("says they paid you")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        StatusBadge("Sent", tone: .info)
                    }
                    .benahCard()

                    VStack(spacing: Space.s12) {
                        row("Amount", Text(payment.amount.formatted()))
                        row("Paid by", HStack(spacing: 6) {
                            PaymentMethodIcon(method: payment.method, style: .inline)
                            Text(payment.method.title)
                        })
                        if let reference = proof?.reference, !reference.isEmpty {
                            row("Reference", Text(reference))
                        }
                        row("Sent", Text(payment.sentAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain)))
                    }
                    .benahCard()

                    // A receipt: what they say they had, so the host checks the right items.
                    QattahPickedItemsCard(title: viewModel.qattah?.hasSeveralPayments(of: payment.payerId) == true
                                              ? "Everything \(firstName) has chosen" : "What \(firstName) had",
                                          lines: viewModel.qattah?.pickedLines(of: payment.payerId) ?? [])

                    if let image {
                        PaymentScreenshotButton(image: image)
                    } else if payment.hasProof && proof == nil {
                        if proofFailed {
                            Button("Couldn't load the reference. Try again") { Task { await loadProof() } }
                                .buttonStyle(.benah(.secondary))
                        } else {
                            SkeletonBlock(height: 120, cornerRadius: Radius.lg)
                        }
                    }
                }
                .padding(Space.s20)
            }
            .setsSheetHeight()
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button("I received it") { confirmReceipt = true }
                        .buttonStyle(.benah(.primary))
                    Button("I didn't receive it") { confirmRejection = true }
                        .buttonStyle(.benah(.tertiary))
                }
                .disabled(busy)
            }
            .benahScreenBackground()
            .navigationTitle("Confirm payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { onDone() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                if let onReport {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Report", role: .destructive) { onReport() }
                            .tint(Color.benah.danger)
                    }
                }
            }
            .alert("Confirm payment received", isPresented: $confirmReceipt) {
                Button("Confirm") { Task { await answer(true) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(payment.method == .cash
                     ? "Confirm that you received \(payment.amount.formatted()) in cash from \(firstName). You can't undo this."
                     : "Confirm that you received \(payment.amount.formatted()) from \(firstName). Check your bank or BenefitPay first. You can't undo this.")
            }
            .alert("Not received?", isPresented: $confirmRejection) {
                Button("Not received", role: .destructive) { Task { await answer(false) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(firstName) will be asked to check it and record it again. You can't undo this.")
            }
            .alert("Something went wrong", isPresented: Binding(get: { viewModel.errorMessage != nil },
                                                               set: { if !$0 { viewModel.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .task { await loadProof() }
        }
        .fittedSheet()
    }

    private func row<Value: View>(_ label: String, _ value: Value) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s12)
            value
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func loadProof() async {
        guard payment.hasProof else { return }
        proofFailed = false
        do {
            proof = try await QattahPaymentService(session: session).proof(of: payment, in: viewModel.qattahId)
            proofFailed = proof == nil
        } catch {
            proofFailed = true
        }
    }

    private func answer(_ received: Bool) async {
        busy = true
        defer { busy = false }
        if await viewModel.answerPayment(payment.id, received: received) {
            toasts.show(received ? "Payment confirmed" : "\(firstName) will check it", tone: .success)
            onDone()
        }
    }
}
