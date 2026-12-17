// SimulatedPaySheet.swift
// Task P1 (first part): the review → paying → done screens of a SIMULATED payment.
// No real money moves. The sheet only shows the steps; the caller's `onPay` does the
// saving (e.g. QattahPaymentService). Written to be reused by Jam'iya and Lammah later.
//
// Two ways to open it:
//   • a fixed amount (pay my share):        SimulatedPaySheet(title:, paidTo:, amount: x) { … }
//   • the payer types it (a contribution):  SimulatedPaySheet(title:, paidTo:, amount: nil) { … }

import SwiftUI

/// The pretend bank said no (the "Simulate a declined payment" switch). Nothing is saved.
private struct SimulatedDecline: LocalizedError {
    var errorDescription: String? { "Your bank declined this payment (simulated). You have not been charged." }
}

struct SimulatedPaySheet: View {
    let title: String
    /// Who receives it, e.g. "Huda · Eid gift".
    let paidTo: String
    /// nil = the payer types the amount.
    let amount: Money?
    /// Shown under the amount field when the payer types it.
    var amountNote: String? = nil
    /// Target collections: what's still missing, to warn when someone gives more than that.
    var stillNeeded: Money? = nil
    /// Does the saving. Throw to show the "didn't go through" screen.
    let onPay: @MainActor (Money, PaymentRecord.Method) async throws -> Void

    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable { case review, paying, done, failed(String) }
    @State private var step: Step = .review
    @State private var method: PaymentRecord.Method = .applePay
    @State private var amountText = ""
    /// The amount at the moment Pay was tapped (the caller's amount can change once it's saved).
    @State private var paidAmount: Money = .zero
    /// Test builds only: make the pretend bank say no, to show the failure screen.
    @State private var simulateDecline = false

    /// The most one payment can be (typed amounts), so a slip like 9999999 can't go through.
    static let maximum = Money(dinars: 10_000)

    private var chosenAmount: Money? { amount ?? Money(text: amountText) }
    private var isOverMaximum: Bool { amount == nil && (chosenAmount ?? .zero) > Self.maximum }
    private var canPay: Bool { (chosenAmount ?? .zero) > .zero && !isOverMaximum }

    /// The note under a typed amount: too much, more than needed, or the caller's note.
    private var typedAmountNote: String? {
        if isOverMaximum { return "The most you can pay at once is \(Self.maximum.formatted())." }
        if let stillNeeded, stillNeeded > .zero, let typed = chosenAmount, typed > stillNeeded {
            return "That's more than the \(stillNeeded.formatted()) still needed. You can still give it."
        }
        return amountNote
    }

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
                if amount == nil, let note = typedAmountNote {
                    Text(note).foregroundStyle(isOverMaximum ? Color.benah.danger : Color.benah.textSecondary)
                }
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
                #if DEBUG
                // Test builds only (not in the App Store build): demo the "didn't go through" screen.
                Toggle("Simulate a declined payment", isOn: $simulateDecline)
                    .benahFont(.caption)
                #endif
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
                if simulateDecline {
                    try await Task.sleep(for: .milliseconds(1200))
                    throw SimulatedDecline()
                }
                try await onPay(pay, method)
                step = .done
            } catch {
                step = .failed(error.localizedDescription)
            }
        }
    }
}
