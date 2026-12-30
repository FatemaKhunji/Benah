// ReceiptItemsCard.swift
// Tasks R1–R2: the items read from a scanned receipt, on the New Qattah page.
// Tap a line to correct or delete it; then VAT, service, discount and the total.
// Each person chooses their own items once it's sent; the host doesn't assign them.

import SwiftUI

struct ReceiptItemsCard: View {
    @Bindable var viewModel: QattahSetupViewModel

    @State private var editing: QattahSetupViewModel.DraftItem?
    @State private var showAdjustments = false
    @Environment(ToastCenter.self) private var toasts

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
            QattahFieldError(text: viewModel.itemsError)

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
        .qattahErrorBorder(viewModel.itemsError != nil, radius: Radius.lg)
        .sheet(item: $editing) { item in
            let isNew = !viewModel.items.contains(where: { $0.id == item.id })
            ReceiptItemEditor(item: item, onSave: { viewModel.save($0) },
                              onDelete: isNew ? nil : { delete(item) })
        }
    }

    private func delete(_ item: QattahSetupViewModel.DraftItem) {
        // As it was in the list, not half-edited.
        guard let saved = viewModel.items.first(where: { $0.id == item.id }), let index = viewModel.delete(saved) else { return }
        let toasts = toasts
        toasts.show("\(saved.name.isEmpty ? "Item" : saved.name) deleted") {
            if viewModel.putBack(saved, at: index) { toasts.show("Undone", tone: .info) }
            else { toasts.show("Can't undo: the receipt was removed.", tone: .danger) }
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
                QattahFieldError(text: QattahSetupViewModel.problem(with: item))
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
            adjustmentRow("VAT", text: $viewModel.vatText, error: viewModel.vatError)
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
            adjustmentRow("Service", text: $viewModel.serviceText, error: viewModel.serviceError)
            adjustmentRow("Discount", text: $viewModel.discountText, error: viewModel.discountError)
        } else {
            textButton("Add VAT, service or discount", icon: .plus) { showAdjustments = true }
        }
    }

    private func adjustmentRow(_ label: String, text: Binding<String>, error: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack {
                Text(label)
                    .foregroundStyle(Color.benah.textSecondary)
                Spacer()
                MoneyKeypadField(label: label, text: text, alignment: .right)
                    .frame(width: 90)
                    .padding(.horizontal, Space.s8)
                    .frame(minHeight: 36)
                    .qattahErrorBorder(error != nil, radius: Radius.sm)
            }
            .benahFont(.bodyM)
            QattahFieldError(text: error)
        }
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
    /// Done was tapped with something missing.
    @State private var showErrors = false
    @State private var confirmDelete = false

    private var nameError: String? {
        guard showErrors || !item.name.isEmpty else { return nil }
        return QattahSetupViewModel.nameProblem(item.name, what: "every item", most: QattahSetupViewModel.longestItemName)
    }
    private var priceError: String? { showErrors ? QattahSetupViewModel.priceProblem(item) : nil }
    private var quantityError: String? { QattahSetupViewModel.quantityProblem(item) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    BenahTextField(label: "Item name", text: $item.name, isRequired: true, error: nameError)
                    BenahMoneyField(label: "Price of one", text: $item.priceText, error: priceError)
                    VStack(spacing: Space.s12) {
                        Stepper("Quantity: \(item.quantity)", value: $item.quantity, in: QattahSetupViewModel.quantities)
                            .benahFont(.bodyMStrong)
                        if let total = item.lineTotal {
                            Divider()
                            QattahValueRow(label: "Line total", value: total.formatted(), isMain: true)
                        }
                    }
                    .benahCard()
                    .qattahErrorBorder(quantityError != nil, radius: Radius.lg)
                    QattahFieldError(text: quantityError)
                    if onDelete != nil {
                        Button("Delete item") { confirmDelete = true }
                            .buttonStyle(.benah(.destructive))
                    }
                }
                .padding(Space.s20)
            }
            .benahScreenBackground()
            .alert("Delete this item?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It comes off the receipt, and the total gets smaller.")
            }
            .navigationTitle("Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        guard QattahSetupViewModel.problem(with: item) == nil else {
                            showErrors = true
                            return
                        }
                        onSave(item)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
