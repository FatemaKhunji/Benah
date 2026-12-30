// SpendingLimitSheet.swift
// Profile → Payment history → Monthly limit: the person sets how much they want to spend
// in a month. Benah tells them when they are close to it and when they reach it.
//
// 📘 Learning note: why the limit is saved on the profile
// It is saved with the person (AppUser.monthlyLimit), so it follows them to a new phone.

import SwiftUI

struct SpendingLimitSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    private var amount: Money? { Money(text: amountText) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("BHD").foregroundStyle(Color.benah.textSecondary)
                        TextField("0.000", text: $amountText)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                    }
                } footer: {
                    Text("Benah tells you when you reach 80% of it and when you reach it. It never stops a payment.")
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(Color.benah.danger) }
                }
                if session.currentUser?.monthlyLimit != nil {
                    Section { Button("Remove limit", role: .destructive) { Task { await save(nil) } } }
                }
            }
            .navigationTitle("Monthly limit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save(amount) } }
                        .disabled(busy || (amount ?? .zero) <= .zero)
                }
            }
            .onAppear {
                if let limit = session.currentUser?.monthlyLimit { amountText = limit.plainText }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func save(_ limit: Money?) async {
        guard var user = session.currentUser else { return }
        if let limit, limit > Qattah.maximum {
            problem = "The most you can set is \(Qattah.maximum.formatted())."
            return
        }
        user.monthlyLimit = limit
        busy = true
        defer { busy = false }
        do {
            try await session.saveProfile(user)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
