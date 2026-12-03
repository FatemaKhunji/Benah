// PaymentFlowView.swift
// The whole payment flow in one full-screen view (tasks P1 and P2).
// Figma: "07 · Shared payments" → PaymentReview-Jamiya / -ReceiptBill / -LammahCosts.
//
// How a feature screen uses it:
//
//   @State private var payment: PaymentRequest?
//
//   Button("Pay my share") { payment = .qattahShare(qattah, payerId: uid, hostName: "Maryam Ali") }
//       .buttonStyle(.benah(.primary))
//       .fullScreenCover(item: $payment) { request in
//           PaymentFlowView(request: request) { outcome in
//               // optional: runs when the payment succeeded (e.g. show a toast)
//           }
//       }

import SwiftUI

struct PaymentFlowView: View {
    let request: PaymentRequest
    /// Called once, after a successful payment, when the person taps Done.
    var onPaid: ((PaymentOutcome) -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: PaymentViewModel?

    var body: some View {
        ZStack {
            if let viewModel {
                content(viewModel)
                    .transition(.opacity)
                if let dialog = viewModel.dialog {
                    PaymentDialogView(dialog: dialog, viewModel: viewModel)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(1)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel?.step)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: viewModel?.dialog)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        // A small vibration when the payment fails or succeeds.
        .sensoryFeedback(trigger: viewModel?.step) { _, step in
            switch step {
            case .failed?: .error
            case .succeeded?: .success
            default: nil
            }
        }
        // While the "bank" is working, swiping the screen away is blocked.
        .interactiveDismissDisabled(viewModel?.isProcessing ?? false)
        .onAppear {
            if viewModel == nil { viewModel = PaymentViewModel(request: request, session: session) }
        }
    }

    @ViewBuilder
    private func content(_ viewModel: PaymentViewModel) -> some View {
        switch viewModel.step {
        case .review:
            PaymentReviewView(viewModel: viewModel, onBack: { dismiss() })
        case .processing:
            PaymentProcessingView(amount: request.amount)
        case .failed(let message):
            PaymentFailedView(viewModel: viewModel, message: message, onClose: { dismiss() })
        case .succeeded(let outcome):
            PaymentSuccessView(viewModel: viewModel, outcome: outcome) {
                onPaid?(outcome)
                dismiss()
            }
        }
    }
}

// MARK: - Review (Figma: PaymentReview-*)

struct PaymentReviewView: View {
    @Bindable var viewModel: PaymentViewModel
    var onBack: () -> Void

    private var request: PaymentRequest { viewModel.request }

    var body: some View {
        VStack(spacing: 0) {
            PaymentNavBar(title: "Payment review", onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s12) {
                    summaryCard
                    breakdownCard
                    Text("Pay with")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, Space.s8)
                    PaymentMethodPicker(selection: $viewModel.method)
                    #if DEBUG
                    Toggle("Testing: decline the first attempt", isOn: $viewModel.declineFirstAttempt)
                        .toggleStyle(.benah)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .padding(.top, Space.s8)
                    #endif
                }
                .padding(.horizontal, Space.s20)
                .padding(.vertical, Space.s12)
                .paymentReadableWidth()
            }
        }
        .safeAreaInset(edge: .bottom) {
            PaymentBottomBar {
                Button(viewModel.payButtonTitle) { viewModel.payTapped() }
                    .buttonStyle(.benah(.primary))
            }
        }
        .trackScreen("PaymentReview")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            BenahIconView(request.icon, size: 24)
                .foregroundStyle(request.module.color)
                .frame(width: 48, height: 48)
                .background(request.module.tint, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .padding(.bottom, Space.s8)
            Text(request.title)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(request.amount.formatted())
                .benahFont(.amountXL)
                .foregroundStyle(Color.benah.textPrimary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if !request.detail.isEmpty {
                Text(request.detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.vertical, 6) // card padding is 16 × 22 in Figma
        .benahCard()
    }

    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Breakdown")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(request.breakdown) { line in
                PaymentDetailRow(label: line.label, value: line.value)
            }
            Rectangle()
                .fill(Color.benah.borderDefault)
                .frame(height: 1)
                .padding(.vertical, Space.s4)
            PaymentDetailRow(label: "Total", value: request.amount.formatted(), labelIsStrong: true)
        }
        .benahCard()
    }
}

// MARK: - Method picker (Figma: Card (radio group))

struct PaymentMethodPicker: View {
    @Binding var selection: PaymentRecord.Method

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(PaymentRecord.Method.allCases.enumerated()), id: \.element) { index, method in
                if index > 0 {
                    Rectangle().fill(Color.benah.borderDefault).frame(height: 1)
                }
                row(method)
            }
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s4)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .elevation(.card)
    }

    private func row(_ method: PaymentRecord.Method) -> some View {
        Button {
            selection = method
        } label: {
            HStack(spacing: Space.s12) {
                PaymentMethodLogo(method: method, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(method.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(method.subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
                RadioView(isSelected: selection == method)
            }
            .padding(.vertical, Space.s12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selection == method ? [.isButton, .isSelected] : .isButton)
    }
}

/// The square with "Pay", "BP" or a card icon. Brand logos are placeholders on purpose.
struct PaymentMethodLogo: View {
    let method: PaymentRecord.Method
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let text = method.logoText {
                Text(verbatim: text)
                    .font(.custom("Inter-SemiBold", size: size * 0.28))
            } else {
                BenahIconView(.card, size: size / 2)
            }
        }
        .foregroundStyle(Color.benah.brandNavy)
        .frame(width: size, height: size)
        .background(Color.benah.brandNavyTint,
                    in: RoundedRectangle(cornerRadius: size * 0.31, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Shared pieces

/// "Label ............ Value" row used in the breakdown and receipt cards.
struct PaymentDetailRow: View {
    let label: String
    let value: String
    var labelIsStrong = false
    var valueColor: Color = Color.benah.textPrimary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s12) {
            Text(label)
                .benahFont(labelIsStrong ? .bodyMStrong : .bodyM)
                .foregroundStyle(labelIsStrong ? Color.benah.textPrimary : Color.benah.textSecondary)
            Spacer(minLength: Space.s8)
            Text(value)
                .benahFont(.bodyMStrong)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Back button · centred title · empty space of the same width (Figma: Nav bar).
struct PaymentNavBar: View {
    var title: String = ""
    var onBack: () -> Void

    var body: some View {
        HStack(spacing: Space.s8) {
            Button(action: onBack) {
                BenahIconView(.back, size: 20)
                    .foregroundStyle(Color.benah.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Color.benah.bgSurface, in: Circle())
                    .elevation(.card)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Text(title)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s4)
    }
}

/// Buttons pinned to the bottom, with a thin line on top (Figma: Bottom action bar).
struct PaymentBottomBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 10) {
            content
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, 14)
        .padding(.bottom, Space.s8)
        .paymentReadableWidth()
        .background {
            Color.benah.bgCanvas
                .overlay(alignment: .top) { Rectangle().fill(Color.benah.borderDefault).frame(height: 1) }
                .ignoresSafeArea()
        }
    }
}

extension View {
    /// Keeps the payment screens phone-width on iPad, centred.
    func paymentReadableWidth() -> some View {
        frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
}

// MARK: - Previews

#Preview("Jam'iya") {
    PaymentFlowView(request: .jamiyaRound(SampleData.familyCircle, recipientName: "Ahmed Saleh"))
        .environment(AppSession.preview)
}

#Preview("Receipt bill") {
    PaymentFlowView(request: PaymentDemo.receiptRequest)
        .environment(AppSession.preview)
}

#Preview("Lammah costs") {
    PaymentFlowView(request: PaymentDemo.lammahRequest)
        .environment(AppSession.preview)
}
