// QattahSetupView.swift
// Tasks Q2–Q5 (Ghufran Shehab): the setup form for a new Qattah.
// Figma: "EqualSplit-Setup", "CustomSplit-NotBalanced" / "CustomSplit-Balanced",
// "TargetCollection-Setup", "FlexibleCollection-Setup".
//
// One form serves all five kinds; sections appear only for the kinds that need them.
// Receipt (R1–R4): scan with the camera (or pick a photo), fix the lines, add people, send.

import SwiftUI
import PhotosUI

struct QattahSetupView: View {
    let kind: Qattah.Kind
    /// Called after the Qattah is saved, to go back to the Qattah home.
    var onCreated: () -> Void

    @Environment(AppSession.self) private var session
    @State private var viewModel: QattahSetupViewModel?

    var body: some View {
        Group {
            if let viewModel {
                QattahSetupForm(viewModel: viewModel, onCreated: onCreated)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .benahScreenBackground()
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Qattah setup \(kind.rawValue)")
        .task {
            guard viewModel == nil else { return }
            let model = QattahSetupViewModel(kind: kind, session: session)
            viewModel = model
        }
    }
}

struct QattahSetupForm: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onCreated: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts

    /// Which field the cursor is in, so the hint above the button can follow it (change note 7).
    enum Field: Hashable {
        case name, amount, search
        case custom(String)
        case itemName(String), itemPrice(String), vat, service, discount
    }
    @FocusState private var focus: Field?

    // Receipt scanning
    @State private var showCamera = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    var body: some View {
        Form {
            Section("Details") {
                TextField("Name, e.g. Eid weekend villa", text: $viewModel.title)
                    .textInputAutocapitalization(.sentences)
                    .focused($focus, equals: .name)
            }

            if viewModel.kind == .itemised {
                receiptSection
            }

            if viewModel.needsAmount {
                Section(viewModel.amountLabel) {
                    HStack {
                        Text("BHD")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textSecondary)
                        TextField("0.000", text: $viewModel.amountText)
                            .keyboardType(.decimalPad)
                            .focused($focus, equals: .amount)
                            .accessibilityLabel(viewModel.amountLabel)
                    }
                }
            }

            peopleSection

            switch viewModel.kind {
            case .equal: equalPreview
            case .custom: customAmounts
            case .target, .flexible: EmptyView()
            case .itemised: EmptyView()
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
        .safeAreaInset(edge: .bottom) { createBar }
        .fullScreenCover(isPresented: $showCamera) {
            ReceiptCamera { pages in
                showCamera = false
                read(pages)
            }
            .ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                photo = nil
                if let data, let image = UIImage(data: data) { read([image]) } else {
                    viewModel.errorMessage = ReceiptScanner.Failure().localizedDescription
                }
            }
        }
        .alert("Couldn't save", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: Receipt (R1–R2)

    @ViewBuilder
    private var receiptSection: some View {
        Section {
            HStack(spacing: Space.s12) {
                if ReceiptCamera.isAvailable {
                    Button { showCamera = true } label: {
                        Label("Scan receipt", systemImage: "doc.viewfinder")
                    }
                    .buttonStyle(.benah(.primary))
                }
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(ReceiptCamera.isAvailable ? "Photo" : "Choose a photo", systemImage: "photo")
                }
                .buttonStyle(.benah(.secondary))
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .disabled(isReading)

            if isReading {
                HStack(spacing: Space.s8) {
                    ProgressView()
                    Text("Reading the receipt…").foregroundStyle(Color.benah.textSecondary)
                }
            }
        } header: {
            Text("Receipt")
        } footer: {
            Text("Hold the phone over the receipt: it's captured by itself. Nothing is uploaded; the text is read on your phone.")
        }

        if !viewModel.items.isEmpty {
            Section {
                ForEach($viewModel.items) { $item in
                    itemRow($item)
                }
                .onDelete { viewModel.removeItems(at: $0) }

                Button { viewModel.addItem() } label: {
                    Label("Add an item", systemImage: "plus")
                }

            } header: {
                Text("Items (\(viewModel.items.count))")
            } footer: {
                Text("Swipe left to remove a line. Everyone ticks what they had.")
            }

            Section {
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
                LabeledContent("Total") {
                    Text(viewModel.receiptTotal.formatted()).benahFont(.bodyMStrong)
                }
            } header: {
                Text("VAT, service and discount")
            } footer: {
                if let printed = viewModel.totalMismatch {
                    Text("The receipt says \(printed.formatted()). Check the lines for a misread price.")
                        .foregroundStyle(Color.benah.danger)
                } else {
                    Text("Shared in proportion to what each person had.")
                }
            }
        } else {
            Section {
                Button { viewModel.addItem() } label: {
                    Label("Type the items instead", systemImage: "keyboard")
                }
            }
        }
    }

    /// One line: the name and line total, then the quantity and the price of one.
    private func itemRow(_ item: Binding<QattahSetupViewModel.DraftItem>) -> some View {
        let value = item.wrappedValue
        return VStack(alignment: .leading, spacing: Space.s8) {
            HStack(spacing: Space.s8) {
                TextField("Item", text: item.name)
                    .focused($focus, equals: .itemName(value.id))
                if value.quantity > 1, let total = value.lineTotal {
                    Text(total.formatted())
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                }
            }
            HStack(spacing: Space.s8) {
                Stepper(value: item.quantity, in: 1...999) {
                    Text("\(value.quantity) ×")
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .fixedSize()
                .accessibilityLabel("Quantity of \(value.name)")
                .accessibilityValue("\(value.quantity)")
                Spacer()
                TextField("0.000", text: item.priceText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    .focused($focus, equals: .itemPrice(value.id))
                    .foregroundStyle(value.price == nil ? Color.benah.danger : Color.benah.textPrimary)
                    .accessibilityLabel("Price of one \(value.name)")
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

    /// Reads the photos' text and fills the item lines.
    private func read(_ pages: [UIImage]) {
        guard !pages.isEmpty else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let rows = try await ReceiptScanner.rows(in: pages)
                viewModel.applyScan(rows: rows)
                if viewModel.items.isEmpty {
                    viewModel.errorMessage = "No prices found on this photo. Try again, or type the items."
                }
            } catch {
                viewModel.errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: People (change note 1: search like the Jam'iya invite screen)

    private var peopleSection: some View {
        Section {
            // A mobile-number field with a contacts button, then the people added.
            QattahAddPeople(viewModel: viewModel, focus: $focus)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        } header: {
            HStack {
                Text("People")
                Spacer()
                Text("\(viewModel.participantIds.count) chosen")
            }
        } footer: {
            Text("You're always included. Only people with a Benah account can be added.")
        }
    }

    // MARK: Equal split (Q2)

    @ViewBuilder
    private var equalPreview: some View {
        let shares = viewModel.equalShares
        if !shares.isEmpty {
            Section("Each person pays") {
                ForEach(viewModel.participantIds, id: \.self) { id in
                    LabeledContent(viewModel.name(for: id), value: (shares[id] ?? .zero).formatted())
                }
            }
        }
    }

    // MARK: Custom split (Q3)

    /// Shows once people are added (like the equal split preview).
    @ViewBuilder
    private var customAmounts: some View {
        if !viewModel.selectedIds.isEmpty {
        Section {
            ForEach(viewModel.participantIds, id: \.self) { id in
                HStack {
                    Text(viewModel.name(for: id))
                        .benahFont(.bodyM)
                    Spacer()
                    TextField("0.000", text: customBinding(for: id))
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .custom(id))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                        .accessibilityLabel("Amount for \(viewModel.name(for: id))")
                }
            }
        } header: {
            HStack {
                Text("Amounts")
                Spacer()
                // A small text button on the header line, not a full-width button.
                Button("Start with equal shares") { viewModel.startWithEqualShares() }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                    .textCase(nil)
                    .disabled(viewModel.amount == nil)
            }
        } footer: {
            Text(viewModel.remaining == .zero ? "Balanced" : "Remaining \(viewModel.remaining.formatted())")
                .benahFont(.caption)
                .foregroundStyle(viewModel.remaining == .zero ? Color.benah.success : Color.benah.danger)
        }
        }
    }

    private func customBinding(for id: String) -> Binding<String> {
        Binding(get: { viewModel.customTexts[id] ?? "" },
                set: { viewModel.customTexts[id] = $0 })
    }

    // MARK: Create button

    private var createBar: some View {
        VStack(spacing: Space.s8) {
            if let limit = viewModel.overLimitMessage {
                Text(limit)
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.danger)
                    .multilineTextAlignment(.center)
            } else if let message = hint {
                Text(message)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)
            }
            Button(viewModel.isSaving ? "Creating…" : createTitle) {
                Task {
                    if await viewModel.create() {
                        toasts.show("\(viewModel.title) created")
                        onCreated()
                    }
                }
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

    /// The small line above the button: only for collections, saying how giving works.
    private var hint: String? {
        switch viewModel.kind {
        case .target: "Members give what they want until the target is reached. You can end it at any time."
        case .flexible: "No target: each person chooses what to give. You can end it at any time."
        default: nil
        }
    }

    private var createTitle: String {
        switch viewModel.kind {
        case .equal, .custom: "Send payment requests"
        case .itemised: "Send to everyone"
        default: "Create collection"
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}
