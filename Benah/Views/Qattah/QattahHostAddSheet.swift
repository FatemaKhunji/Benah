// QattahHostAddSheet.swift
// The host adds an amount to their own collection. The host holds the money, so there is
// nobody to confirm it: no payment method, no proof, no "waiting" step. It counts at once.
//
// 📘 Learning note: why a different sheet?
// A member's payment goes to the host and needs the host to say "received". The host cannot
// confirm their own money, so asking for a method and a screenshot would only be extra work.

import SwiftUI

struct QattahHostAddSheet: View {
    let qattah: Qattah
    /// What is still missing for a target (nil for other collections).
    let stillNeeded: Money?
    /// Saves the amount. Throws a readable error when it can't.
    let onAdd: @MainActor (Money) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var amountText = ""
    @State private var problem: String?
    @State private var busy = false

    private var amount: Money? { Money(text: amountText) }
    private var isOverMaximum: Bool { (amount ?? .zero) > Qattah.maximum }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s20) {
                    VStack(spacing: Space.s8) {
                        HStack(spacing: Space.s8) {
                            Text("BHD")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textSecondary)
                            MoneyKeypadField(label: "Amount", text: $amountText, style: .amountL,
                                             hugsText: true, startsFocused: true)
                                .fixedSize()
                        }
                        quickAmounts
                        Text("to \(qattah.title)")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                        if isOverMaximum {
                            Text("The most you can add at once is \(Qattah.maximum.formatted()).")
                                .benahFont(.caption).foregroundStyle(Color.benah.danger)
                        } else if let stillNeeded, stillNeeded > .zero {
                            Text("\(stillNeeded.formatted()) still needed.")
                                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                    Label("You organise this, so it is added straight away. Nobody needs to confirm it.",
                          systemImage: "info.circle")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .padding(Space.s20)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle("Add an amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    if let problem {
                        Text(problem).benahFont(.caption).foregroundStyle(Color.benah.danger)
                    }
                    Button { Task { await add() } } label: {
                        if busy {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(amount.map { "Add \($0.formatted())" } ?? "Add")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy || (amount ?? .zero) <= .zero || isOverMaximum)
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .presentationDetents([.large])
    }

    /// One tap fills the amount: BHD 5, BHD 10, or what a target still needs.
    private var quickAmounts: some View {
        HStack(spacing: Space.s8) {
            quick("BHD 5", Money(dinars: 5))
            quick("BHD 10", Money(dinars: 10))
            if let stillNeeded, stillNeeded > .zero { quick("What's left", stillNeeded) }
        }
    }

    private func quick(_ title: String, _ value: Money) -> some View {
        Button(title) { amountText = value.plainText }
            .benahFont(.labelM)
            .padding(.horizontal, Space.s12)
            .padding(.vertical, 6)
            .background(Color.benah.bgSurface, in: Capsule())
            .overlay(Capsule().stroke(Color.benah.brandNavy.opacity(0.25)))
            .foregroundStyle(Color.benah.brandNavy)
            .buttonStyle(.plain)
    }

    private func add() async {
        guard let amount, amount > .zero, !isOverMaximum else { return }
        problem = nil
        busy = true
        defer { busy = false }
        do {
            try await onAdd(amount)
            toasts.show("\(amount.formatted()) added", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
