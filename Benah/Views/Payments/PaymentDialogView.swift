// PaymentDialogView.swift
// The pop-up after tapping Pay. Figma: ConfirmPayment (card), ApplePayConfirm,
// OpeningBenefitPay. All three are SIMULATED: Apple Pay and BenefitPay "approve"
// by themselves after a moment (see PaymentViewModel.waitForWalletApproval).

import SwiftUI

struct PaymentDialogView: View {
    let dialog: PaymentViewModel.Dialog
    let viewModel: PaymentViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var request: PaymentRequest { viewModel.request }

    var body: some View {
        ZStack {
            Color.benah.backdrop
                .ignoresSafeArea()
                .onTapGesture { viewModel.cancelDialog() }
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                icon
                Text(title)
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(message)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if dialog != .confirmCard {
                    // Apple Pay / BenefitPay: we wait for the (pretend) approval.
                    ProgressView()
                        .tint(Color.benah.brandNavy)
                        .accessibilityLabel("Waiting for approval")
                }
                VStack(spacing: 10) {
                    if dialog == .confirmCard {
                        Button("Confirm payment") { Task { await viewModel.confirm() } }
                            .buttonStyle(.benah(.primary))
                    }
                    Button("Cancel") { viewModel.cancelDialog() }
                        .buttonStyle(.benah(.tertiary))
                }
                .padding(.top, Space.s4)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s24)
            .frame(maxWidth: 329)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .elevation(.sheet)
            .padding(.horizontal, Space.s32)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        // Starts the wallet's pretend approval; cancelled automatically when the dialog closes.
        .task(id: dialog) { await viewModel.waitForWalletApproval() }
    }

    @ViewBuilder
    private var icon: some View {
        switch dialog {
        case .confirmCard:
            BenahIconView(.lock, size: 28)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 56, height: 56)
                .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 17.5, style: .continuous))
        case .applePay:
            PaymentMethodLogo(method: .applePay, size: 56)
        case .benefitPay:
            PaymentMethodLogo(method: .benefitPay, size: 56)
        }
    }

    private var title: String {
        switch dialog {
        case .confirmCard: "Pay \(request.amount.formatted())?"
        case .applePay: request.amount.formatted()
        case .benefitPay: "Opening BenefitPay…"
        }
    }

    private var message: String {
        switch dialog {
        case .confirmCard: "From debit card •••• 4821 for \(request.paidTo)."
        case .applePay: "Double-click the side button to pay with Apple Pay."
        case .benefitPay: "Approve the payment in BenefitPay. You’ll come back here automatically."
        }
    }
}

#Preview {
    let model = PaymentViewModel(request: .jamiyaRound(SampleData.familyCircle, recipientName: "Ahmed Saleh"),
                                 session: .preview)
    return PaymentDialogView(dialog: .confirmCard, viewModel: model)
}
