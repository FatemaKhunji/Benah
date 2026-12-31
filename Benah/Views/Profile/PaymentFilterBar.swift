// PaymentFilterBar.swift
//
// Purpose: three drop-down menus for Payment history: one for the module
// (All, Jam'iya, Qattah), one for sent or received, and one for the status
// (Any, Paid, Pending, Failed).
// It doesn't filter anything itself. It only changes the two values it is given,
// and the view model does the filtering.
//
// 📘 Learning note: @Binding means "this value belongs to the screen before me".
// When a menu choice is made and I change `module` here, the other screen's value changes too.

import SwiftUI

struct PaymentFilterBar: View {
    @Binding var module: Module?
    @Binding var status: PaymentRecord.Status?
    @Binding var direction: PaymentDirection?

    var body: some View {
        HStack(spacing: Space.s8) {
            Menu {
                Picker("Type", selection: $direction) {
                    Text("All").tag(PaymentDirection?.none)
                    Text("Sent").tag(PaymentDirection?.some(.sent))
                    Text("Received").tag(PaymentDirection?.some(.received))
                }
            } label: {
                menuLabel("Type", value: direction?.title ?? "All")
            }

            Menu {
                Picker("Module", selection: $module) {
                    Text("All").tag(Module?.none)
                    ForEach(PaymentHistory.payingModules, id: \.self) { item in
                        Text(item.displayName).tag(Module?.some(item))
                    }
                }
            } label: {
                menuLabel("Module", value: module?.displayName ?? "All")
            }

            Menu {
                Picker("Status", selection: $status) {
                    Text("Any").tag(PaymentRecord.Status?.none)
                    Text("Paid").tag(PaymentRecord.Status?.some(.succeeded))
                    Text("Pending").tag(PaymentRecord.Status?.some(.processing))
                    Text("Failed").tag(PaymentRecord.Status?.some(.failed))
                }
            } label: {
                menuLabel("Status", value: statusName)
            }
        }
    }

    private var statusName: String {
        switch status {
        case .none: "Any"
        case .succeeded: "Paid"
        case .processing: "Pending"
        case .failed: "Failed"
        }
    }

    private func menuLabel(_ title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text("\(title): \(value)")
                .benahFont(.labelM)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            BenahIconView(.down, size: 12)
        }
        .foregroundStyle(Color.benah.textPrimary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(Color.benah.bgSurface, in: Capsule())
    }
}
