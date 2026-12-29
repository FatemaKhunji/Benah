// ReceiptItemsCard.swift
// Tasks R1–R2: the items read from a scanned receipt, on the New Qattah page.
// Tap a line to correct or delete it; then VAT, service, discount and the total.
// Each person chooses their own items once it's sent; the host doesn't assign them.

import SwiftUI

struct ReceiptItemsCard: View {
    @Bindable var viewModel: QattahSetupViewModel

    @State private var editing: QattahSetupViewModel.DraftItem?
    @State private var showAdjustments = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Receipt items")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(viewModel.items.count)")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            Text("Tap a line to correct it. Once sent, everyone chooses what they had and pays.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)

            ForEach(viewModel.items) { item in
                Button { editing = item } label: { row(item) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit this item")
                Divider()
            }

            textButton("Add a missed item", icon: .plus) { editing = viewModel.newItem() }
            Divider()
            adjustments
            Divider()
            total
        }
        .benahCard()
        .sheet(item: $editing) { item in
            let isNew = !viewModel.items.contains(where: { $0.id == item.id })
            ReceiptItemEditor(item: item, onSave: { viewModel.save($0) },
                              onDelete: isNew ? nil : { viewModel.delete(item) })
        }
    }

    private func row(_ item: QattahSetupViewModel.DraftItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name.isEmpty ? "Unnamed item" : item.name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if item.quantity > 1, let price = item.price {
                    Text("\(item.quantity) × \(price.formatted())")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer()
            Text(item.lineTotal?.formatted() ?? "No price")
                .benahFont(.bodyMStrong)
                .foregroundStyle(item.lineTotal == nil ? Color.benah.danger : Color.benah.textPrimary)
        }
        .frame(minHeight: 36)
        .contentShape(Rectangle())
    }

    private func textButton(_ title: LocalizedStringKey, icon: BenahIcon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s8) {
                BenahIconView(icon, size: 16)
                Text(title).benahFont(.bodyMStrong)
            }
            .foregroundStyle(Color.benah.qattah)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: VAT, service, discount

    @ViewBuilder
    private var adjustments: some View {
        if showAdjustments || !(viewModel.vatText + viewModel.serviceText + viewModel.discountText).isEmpty {
            adjustmentRow("VAT", text: $viewModel.vatText)
            if viewModel.vat > .zero {
                Toggle("Item prices already include VAT", isOn: $viewModel.vatIncluded)
                    .benahFont(.bodyM)
                    .tint(Color.benah.qattah)
                if viewModel.vatNeedsCheck {
                    Label("Check this: the receipt doesn't make it clear.", systemImage: "exclamationmark.triangle.fill")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            }
            adjustmentRow("Service", text: $viewModel.serviceText)
            adjustmentRow("Discount", text: $viewModel.discountText)
        } else {
            textButton("Add VAT, service or discount", icon: .plus) { showAdjustments = true }
        }
    }

    private func adjustmentRow(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer()
            TextField("0.000", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
                .accessibilityLabel(label)
        }
        .benahFont(.bodyM)
        .frame(minHeight: 36)
        // Once shown they stay, even if every amount is cleared while typing.
        .onAppear { showAdjustments = true }
    }

    // MARK: Total

    private var total: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack {
                Text("Receipt total")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Text(viewModel.receiptTotal.formatted())
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.qattah)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            if viewModel.rounding != .zero {
                Text("Rounded to the receipt's total.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if viewModel.totalNotFound {
                Text("Couldn't find the receipt's total. Compare every line with the receipt.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }
            if let printed = viewModel.totalMismatch {
                Text("The receipt says \(printed.formatted()). Check the lines for a misread price.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }
        }
    }
}

/// Corrects one line: name, quantity and the price of one.
private struct ReceiptItemEditor: View {
    @State var item: QattahSetupViewModel.DraftItem
    var onSave: (QattahSetupViewModel.DraftItem) -> Void
    /// nil for a new item: there is nothing to delete yet.
    var onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    private var isValid: Bool {
        !item.name.trimmingCharacters(in: .whitespaces).isEmpty && (item.price ?? .zero) > .zero
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    BenahTextField(label: "Item name", text: $item.name)
                    BenahTextField(label: "Price of one", text: $item.priceText, placeholder: "0.000",
                                   prefix: "BHD", keyboard: .decimalPad)
                    VStack(spacing: Space.s12) {
                        Stepper("Quantity: \(item.quantity)", value: $item.quantity, in: 1...999)
                            .benahFont(.bodyMStrong)
                        if let total = item.lineTotal {
                            Divider()
                            QattahValueRow(label: "Line total", value: total.formatted(), isMain: true)
                        }
                    }
                    .benahCard()
                    if let onDelete {
                        Button("Delete item") {
                            onDelete()
                            dismiss()
                        }
                        .buttonStyle(.benah(.destructive))
                    }
                }
                .padding(Space.s20)
            }
            .benahScreenBackground()
            .navigationTitle("Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(item)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
