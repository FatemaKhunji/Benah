// ReceiptSetupForm.swift
// Tasks R1–R2: creating a receipt Qattah.
//   1. who is in it (with what each person has been given so far)
//   2. scan the receipt
//   3. assign items, or leave them for everyone to pick
//   4. check the total, review and send

import SwiftUI
import PhotosUI

struct ReceiptSetupForm: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onCreated: () -> Void

    @Environment(ToastCenter.self) private var toasts
    @FocusState private var focus: Field?

    private enum Field: Hashable { case name, vat, service, discount }

    @State private var addingPeople = false
    @State private var editing: QattahSetupViewModel.DraftItem?
    @State private var reviewing = false
    @State private var showAdjustments = false

    // Scanning
    @State private var choosingSource = false
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    var body: some View {
        Form {
            Section("Details") {
                TextField("Name, e.g. Friday dinner", text: $viewModel.title)
                    .textInputAutocapitalization(.sentences)
                    .focused($focus, equals: .name)
            }
            peopleSection
            scanSection
            if !viewModel.items.isEmpty {
                itemsSection
                adjustmentsSection
                totalSection
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
        .safeAreaInset(edge: .bottom) { reviewBar }
        .sheet(isPresented: $addingPeople) { AddPeopleSheet(viewModel: viewModel) }
        .sheet(item: $editing) { item in
            ReceiptItemEditor(item: item) { viewModel.save($0) }
        }
        .sheet(isPresented: $reviewing) {
            ReceiptReviewSheet(viewModel: viewModel) {
                Task {
                    if await viewModel.create() {
                        reviewing = false
                        toasts.show("\(viewModel.title) created")
                        onCreated()
                    }
                }
            }
        }
        .confirmationDialog("Scan the receipt", isPresented: $choosingSource) {
            Button("Use the camera") { showCamera = true }
            Button("Choose a photo") { showPhotos = true }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .fullScreenCover(isPresented: $showCamera) {
            ReceiptCamera { pages in
                showCamera = false
                read(pages, cropToPaper: false) // the camera already crops
            }
            .ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                photo = nil
                if let data, let image = UIImage(data: data) { read([image], cropToPaper: true) } else {
                    viewModel.errorMessage = ReceiptScanner.Failure().localizedDescription
                }
            }
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: People

    private var peopleSection: some View {
        let amounts = viewModel.assignedAmounts
        return Section {
            ForEach(viewModel.participantIds, id: \.self) { id in
                let isHost = id == viewModel.hostId
                HStack(spacing: Space.s12) {
                    AvatarView(initials: viewModel.name(for: id).initials)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.name(for: id))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if isHost {
                            Text("Included automatically")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    Spacer()
                    if let amount = amounts[id], amount > .zero {
                        Text(amount.formatted())
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                }
                .accessibilityElement(children: .combine)
                .swipeActions {
                    if !isHost {
                        Button("Remove", role: .destructive) { viewModel.remove(id) }
                    }
                }
            }
            Button {
                focus = nil
                addingPeople = true
            } label: {
                Label("Add people", systemImage: "plus")
                    .foregroundStyle(Color.benah.qattah)
            }
        } footer: {
            Text("You're always included. Only people with a Benah account can be added. Swipe left to remove someone.")
        }
    }

    // MARK: Scan

    private var scanSection: some View {
        Section {
            Button {
                focus = nil
                if ReceiptCamera.isAvailable { choosingSource = true } else { showPhotos = true }
            } label: {
                HStack(spacing: Space.s16) {
                    if isReading {
                        ProgressView()
                    } else {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 30))
                            .foregroundStyle(Color.benah.qattah)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scanTitle)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.qattah)
                        Text(viewModel.items.isEmpty ? "Read on your phone · nothing is uploaded" : "Tap to scan again")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer()
                }
                .padding(Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                        .strokeBorder(Color.benah.borderStrong, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isReading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private var scanTitle: String {
        if isReading { return "Reading the receipt…" }
        return viewModel.items.isEmpty ? "Scan receipt" : "Receipt scanned"
    }

    // MARK: Items

    private var itemsSection: some View {
        Section {
            ForEach(viewModel.items) { item in
                VStack(alignment: .leading, spacing: Space.s8) {
                    Button { editing = item } label: {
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
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit this item")

                    Picker("Who had \(item.name)", selection: assignment(of: item)) {
                        Text("Everyone picks").tag(String?.none)
                        ForEach(viewModel.participantIds, id: \.self) { id in
                            Text(viewModel.name(for: id)).tag(String?.some(id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(Color.benah.qattah)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                }
                .padding(.vertical, Space.s4)
            }
            .onDelete { viewModel.removeItems(at: $0) }

            Button { editing = viewModel.newItem() } label: {
                Label("Add a missed item", systemImage: "plus")
                    .foregroundStyle(Color.benah.qattah)
            }
        } header: {
            Text("Assign receipt items")
        } footer: {
            Text("Tap a line to correct it, swipe left to remove it. Leave \"Everyone picks\" and people tick their own.")
        }
    }

    private func assignment(of item: QattahSetupViewModel.DraftItem) -> Binding<String?> {
        Binding(get: { viewModel.assignee(of: item) },
                set: { viewModel.assign(item.id, to: $0) })
    }

    // MARK: VAT, service, discount

    private var hasAdjustments: Bool {
        !(viewModel.vatText + viewModel.serviceText + viewModel.discountText).isEmpty
    }

    private var adjustmentsSection: some View {
        Section {
            if hasAdjustments || showAdjustments {
                adjustmentRow("VAT", text: $viewModel.vatText, field: .vat)
                if viewModel.vat > .zero {
                    Toggle("Item prices already include VAT", isOn: $viewModel.vatIncluded)
                        .tint(Color.benah.qattah)
                    if viewModel.vatNeedsCheck {
                        Label("Check this: the receipt doesn't make it clear.", systemImage: "exclamationmark.triangle.fill")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.danger)
                    }
                }
                adjustmentRow("Service", text: $viewModel.serviceText, field: .service)
                adjustmentRow("Discount", text: $viewModel.discountText, field: .discount)
            } else {
                Button("Add VAT, service or discount") { showAdjustments = true }
                    .foregroundStyle(Color.benah.qattah)
            }
        }
    }

    private func adjustmentRow(_ label: String, text: Binding<String>, field: Field) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer()
            TextField("0.000", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
                .focused($focus, equals: field)
                .accessibilityLabel(label)
        }
    }

    // MARK: Total and review

    private var totalSection: some View {
        Section {
            HStack(spacing: Space.s12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Receipt total")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(assignedSummary)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                Text(viewModel.receiptTotal.formatted())
                    .benahFont(.amountL)
                    .foregroundStyle(Color.benah.qattah)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
        } footer: {
            if let printed = viewModel.totalMismatch {
                Text("The receipt says \(printed.formatted()). Check the lines for a misread price.")
                    .foregroundStyle(Color.benah.danger)
            }
        }
    }

    private var assignedSummary: String {
        let left = viewModel.unassignedCount
        if left == 0 { return "All items assigned" }
        return "\(viewModel.items.count - left) assigned · \(left) for everyone to pick"
    }

    private var reviewBar: some View {
        VStack(spacing: Space.s8) {
            // Says why the button is off.
            if let message = viewModel.validationMessage {
                Text(message)
                    .benahFont(.caption)
                    .foregroundStyle(viewModel.overLimitMessage == nil ? Color.benah.textSecondary : Color.benah.danger)
                    .multilineTextAlignment(.center)
            }
            Button("Review Qattah") {
                focus = nil
                reviewing = true
            }
            .buttonStyle(.benah(.primary))
            .disabled(!viewModel.canCreate)
        }
        .padding(.horizontal, Space.s20)
        .padding(.vertical, Space.s12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.benah.bgCanvas)
    }

    /// Reads the photos' text and fills the item lines.
    private func read(_ pages: [UIImage], cropToPaper: Bool) {
        guard !pages.isEmpty else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let rows = try await ReceiptScanner.rows(in: pages, cropToPaper: cropToPaper)
                viewModel.applyScan(rows: rows)
                if viewModel.items.isEmpty {
                    viewModel.errorMessage = "No prices found on this photo. Try again in good light, with the whole receipt in view."
                }
            } catch {
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        // While the review sheet is open it shows its own alert.
        Binding(get: { viewModel.errorMessage != nil && !reviewing },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}

// MARK: - Sheets

/// The mobile-number field and contacts button, in a sheet.
private struct AddPeopleSheet: View {
    let viewModel: QattahSetupViewModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: QattahSetupForm.Field?

    var body: some View {
        NavigationStack {
            ScrollView {
                QattahAddPeople(viewModel: viewModel, focus: $focus)
                    .padding(Space.s20)
            }
            .benahScreenBackground()
            .navigationTitle("Add people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Corrects one line: name, quantity and the price of one.
private struct ReceiptItemEditor: View {
    @State var item: QattahSetupViewModel.DraftItem
    var onSave: (QattahSetupViewModel.DraftItem) -> Void

    @Environment(\.dismiss) private var dismiss

    private var isValid: Bool {
        !item.name.trimmingCharacters(in: .whitespaces).isEmpty && (item.price ?? .zero) > .zero
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Item name", text: $item.name)
                Stepper("Quantity: \(item.quantity)", value: $item.quantity, in: 1...999)
                HStack {
                    Text("Price of one")
                    Spacer()
                    TextField("0.000", text: $item.priceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                        .accessibilityLabel("Price of one")
                }
                if let total = item.lineTotal {
                    LabeledContent("Line total", value: total.formatted())
                }
            }
            .scrollContentBackground(.hidden)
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
        .presentationDetents([.medium])
    }
}

/// The last look before everyone is told.
private struct ReceiptReviewSheet: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onSend: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let amounts = viewModel.assignedAmounts
        NavigationStack {
            Form {
                Section(viewModel.title) {
                    LabeledContent("Receipt total", value: viewModel.receiptTotal.formatted())
                    LabeledContent("Items", value: "\(viewModel.items.count)")
                }
                Section {
                    ForEach(viewModel.participantIds, id: \.self) { id in
                        LabeledContent(viewModel.name(for: id), value: (amounts[id] ?? .zero).formatted())
                    }
                } header: {
                    Text("Assigned so far")
                } footer: {
                    if viewModel.unassignedCount > 0 {
                        Text("\(viewModel.unassignedCount) item\(viewModel.unassignedCount == 1 ? "" : "s") still to be ticked. Shares are final once you finalise.")
                    } else {
                        Text("Shares are final once you finalise.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .benahScreenBackground()
            .navigationTitle("Review Qattah")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(viewModel.isSaving ? "Sending…" : "Send to everyone", action: onSend)
                    .buttonStyle(.benah(.primary))
                    .disabled(!viewModel.canCreate)
                    .padding(.horizontal, Space.s20)
                    .padding(.vertical, Space.s12)
                    .background(Color.benah.bgCanvas)
            }
            .alert("Couldn't save", isPresented: Binding(get: { viewModel.errorMessage != nil },
                                                         set: { if !$0 { viewModel.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }
}
