// PaymentStatusViews.swift
// The screens after "Confirm": processing, failed and success.
// Figma: Processing-FirstAttempt / Processing-Retry / Processing-ReceiptBill / Processing-LammahCosts,
//        PaymentFailed, PaymentSuccess-Jamiya / -ReceiptBill / -LammahCosts.

import SwiftUI

// MARK: - Processing

struct PaymentProcessingView: View {
    let amount: Money

    var body: some View {
        VStack(spacing: 18) {
            PaymentSpinner()
            Text("Processing \(amount.formatted())…")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text("This usually takes a few seconds. Please don't close the app.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Space.s32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .trackScreen("PaymentProcessing")
    }
}

/// 72 pt ring that turns. With Reduce Motion on, it stays still.
struct PaymentSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.benah.brandNavyTint, lineWidth: 6)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(Color.benah.brandNavy, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .frame(width: 66, height: 66)
        .frame(width: 72, height: 72)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spinning = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Failed

struct PaymentFailedView: View {
    let viewModel: PaymentViewModel
    let message: String
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PaymentNavBar(onBack: onClose)
            ScrollView {
                VStack(spacing: Space.s12) {
                    BenahIconView(.alert, size: 48)
                        .foregroundStyle(Color.benah.danger)
                        .frame(width: 96, height: 96)
                        .background(Color.benah.dangerTint, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                        .padding(.bottom, Space.s8)
                    Text("Payment didn't go through")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(message)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                    VStack(spacing: Space.s8) {
                        PaymentDetailRow(label: "Amount", value: viewModel.request.amount.formatted())
                        PaymentDetailRow(label: "Method", value: viewModel.method.title)
                        PaymentDetailRow(label: "Status", value: "Unpaid", valueColor: Color.benah.danger)
                    }
                    .benahCard()
                    .padding(.top, Space.s12)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, Space.s24)
                .padding(.top, Space.s32)
                .paymentReadableWidth()
            }
        }
        .safeAreaInset(edge: .bottom) {
            PaymentBottomBar {
                Button("Try again") { Task { await viewModel.retry() } }
                    .buttonStyle(.benah(.primary))
                Button("Use another method") { viewModel.chooseAnotherMethod() }
                    .buttonStyle(.benah(.secondary))
                Button("Back to \(viewModel.request.groupName)", action: onClose)
                    .buttonStyle(.benah(.tertiary))
            }
        }
        .trackScreen("PaymentFailed")
    }
}

// MARK: - Success

struct PaymentSuccessView: View {
    let viewModel: PaymentViewModel
    let outcome: PaymentOutcome
    var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var record: PaymentRecord { outcome.record }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s12) {
                ZStack {
                    Circle().fill(Color.benah.successTint).frame(width: 104, height: 104)
                    Circle().fill(Color.benah.success).frame(width: 68, height: 68)
                    BenahIconView(.check, size: 34).foregroundStyle(Color.white)
                }
                .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
                .opacity(appeared || reduceMotion ? 1 : 0)
                .padding(.bottom, Space.s8)
                .accessibilityHidden(true)

                Text("\(record.amount.formatted()) paid")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(viewModel.successMessage(for: outcome))
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)

                VStack(spacing: Space.s8) {
                    PaymentDetailRow(label: "Reference", value: record.reference ?? record.id)
                    PaymentDetailRow(label: "Date", value: PaymentFormat.dayAndTime(record.createdAt))
                    PaymentDetailRow(label: "Paid to", value: record.paidTo ?? viewModel.request.paidTo)
                    PaymentDetailRow(label: "Paid with", value: record.method.title,
                                     valueColor: Color.benah.textSecondary)
                    PaymentDetailRow(label: "Status", value: "Paid", valueColor: Color.benah.success)
                }
                .benahCard()
                .padding(.top, Space.s12)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.s24)
            .padding(.top, 80)
            .paymentReadableWidth()
        }
        .safeAreaInset(edge: .bottom) {
            PaymentBottomBar {
                Button("Done", action: onDone)
                    .buttonStyle(.benah(.primary))
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7)) { appeared = true }
        }
        .trackScreen("PaymentSuccess")
    }
}

#Preview("Processing") {
    PaymentProcessingView(amount: Money(dinars: 50)).benahScreenBackground()
}
