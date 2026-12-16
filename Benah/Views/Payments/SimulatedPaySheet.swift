// SimulatedPaySheet.swift
// Task P1 (first part): the review → paying → done screens of a SIMULATED payment.
// No real money moves. The sheet only shows the steps; the caller's `onPay` does the
// saving (e.g. QattahPaymentService). Written to be reused by Jam'iya and Lammah later.
//
// Two ways to open it:
//   • a fixed amount (pay my share):        SimulatedPaySheet(title:, paidTo:, amount: x) { … }
//   • the payer types it (a contribution):  SimulatedPaySheet(title:, paidTo:, amount: nil) { … }

import SwiftUI

struct SimulatedPaySheet: View {
    let title: String
    /// Who receives it, e.g. "Huda · Eid gift".
    let paidTo: String
    /// nil = the payer types the amount.
    let amount: Money?
    /// Shown under the amount field when the payer types it.
    var amountNote: String? = nil
    /// Does the saving. Throw to show the "didn't go through" screen.
    let onPay: @MainActor (Money, PaymentRecord.Method) async throws -> Void

    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable { case review, paying, done, failed(String) }
    @State private var step: Step = .review
    @State private var method: PaymentRecord.Method = .applePay
    @State private var amountText = ""
    /// The amount at the moment Pay was tapped (the caller's amount can change once it's saved).
    @State private var paidAmount: Money = .zero

    private var chosenAmount: Money? { amount ?? Money(text: amountText) }
    private var canPay: Bool { (chosenAmount ?? .zero) > .zero }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .review: review
                case .paying: status(icon: nil, title: "Paying…", message: "Please wait a moment.")
                case .done: status(icon: .check, title: "Payment sent",
                                   message: "\(paidAmount.formatted()) to \(paidTo).")
                case .failed(let message): status(icon: .info, title: "Payment didn't go through",
                                                  message: message)
                }
            }
            .benahScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step == .review {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomButton }
        }
        .interactiveDismissDisabled(step == .paying)
        .presentationDetents([.large])
    }

    // MARK: Review

    private var review: some View {
        Form {
            Section {
                if let amount {
                    LabeledContent("Amount", value: amount.formatted())
                } else {
                    HStack {
                        Text("BHD")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textSecondary)
                        TextField("0.000", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Amount")
                    }
                }
                LabeledContent("To", value: paidTo)
            } footer: {
                if amount == nil, let amountNote { Text(amountNote) }
            }

            Section("Pay with") {
                Picker("Pay with", selection: $method) {
                    Text("Apple Pay").tag(PaymentRecord.Method.applePay)
                    Text("BenefitPay").tag(PaymentRecord.Method.benefitPay)
                    Text("Card").tag(PaymentRecord.Method.card)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section {
                Label("Simulated payment. No real money moves.", systemImage: "info.circle")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: Paying / done / failed

    private func status(icon: BenahIcon?, title: String, message: String) -> some View {
        VStack(spacing: Space.s16) {
            if let icon {
                BenahIconView(icon, size: 44)
                    .foregroundStyle(step == .done ? Color.benah.success : Color.benah.danger)
                    .accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Space.s24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Button

    @ViewBuilder
    private var bottomButton: some View {
        Group {
            switch step {
            case .review:
                Button("Pay \((chosenAmount ?? .zero).formatted())") { startPaying() }
                    .buttonStyle(.benah(.primary))
                    .disabled(!canPay)
            case .paying:
                EmptyView()
            case .done:
                Button("Done") { dismiss() }
                    .buttonStyle(.benah(.primary))
            case .failed:
                Button("Back") { step = .review }
                    .buttonStyle(.benah(.secondary))
            }
        }
        .padding(Space.s20)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }

    private func startPaying() {
        guard let pay = chosenAmount, pay > .zero else { return }
        paidAmount = pay
        step = .paying
        Task {
            do {
                try await onPay(pay, method)
                step = .done
            } catch {
                step = .failed(error.localizedDescription)
            }
        }
    }
}
