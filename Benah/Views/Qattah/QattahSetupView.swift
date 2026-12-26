// QattahSetupView.swift
// Tasks Q2–Q5 and R1–R2 (Ghufran Shehab): the "New Qattah" page.
//
// One page serves every type, top to bottom:
//   1. what it is (icon, name, one line)
//   2. the amount, with "Scan receipt" for the two splits
//   3. its name
//   4. the participants
//   5. only when needed: an amount per person, or the scanned items

import SwiftUI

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
        .navigationTitle("New Qattah")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Qattah setup \(kind.rawValue)")
        .task {
            guard viewModel == nil else { return }
            viewModel = QattahSetupViewModel(kind: kind, session: session)
        }
    }
}

struct QattahSetupForm: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onCreated: () -> Void

    @Environment(ToastCenter.self) private var toasts
    @State private var reviewing = false

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                hero
                if viewModel.kind != .flexible { amountCard }
                BenahTextField(label: viewModel.isSplit ? "Name" : "Collection name", text: $viewModel.title,
                               placeholder: viewModel.isSplit ? "e.g. Friday dinner" : "e.g. Sara's birthday gift")
                QattahParticipantsCard(viewModel: viewModel)
                if viewModel.byItems {
                    ReceiptItemsCard(viewModel: viewModel)
                } else if viewModel.kind == .custom, !viewModel.selectedIds.isEmpty {
                    customAmounts
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $reviewing) {
            QattahReviewSheet(viewModel: viewModel) { send() }
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: 1. What it is

    private var hero: some View {
        VStack(spacing: Space.s8) {
            BenahIconView(viewModel.savedKind.icon, size: 26)
                .foregroundStyle(Color.benah.qattah)
                .frame(width: 56, height: 56)
                .background(Color.benah.qattahTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .accessibilityHidden(true)
            Text(viewModel.savedKind.headline)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(viewModel.savedKind.explanation)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    // MARK: 2. The amount

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if viewModel.needsAmount {
                BenahTextField(label: viewModel.amountLabel, text: $viewModel.amountText,
                               placeholder: "0.000", prefix: "BHD", keyboard: .decimalPad)
                if let items = viewModel.amountMismatch {
                    Text("The scanned items add up to \(items.formatted()). Check the total.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
                }
            } else {
                HStack {
                    Text("Bill total")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    Text(viewModel.receiptTotal.formatted())
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.qattah)
                }
                .accessibilityElement(children: .combine)
            }
            if viewModel.isSplit {
                HStack {
                    ReceiptScanButton(viewModel: viewModel)
                    Spacer()
                    if !viewModel.items.isEmpty || viewModel.byItems {
                        Button("Remove") { viewModel.removeReceipt() }
                            .benahFont(.labelM)
                            .foregroundStyle(Color.benah.danger)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Remove the receipt")
                    }
                }
                // Scanned: split the total, or let everyone choose what they had.
                if !viewModel.items.isEmpty || viewModel.byItems {
                    Picker("How to split", selection: $viewModel.byItems) {
                        Text(viewModel.kind == .equal ? "Same share" : "Type amounts").tag(false)
                        Text("Everyone picks items").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .benahCard()
    }

    // MARK: 5. Custom split: an amount per person (Q3)

    private var customAmounts: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Amounts")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Start with equal shares") { viewModel.startWithEqualShares() }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                    .disabled(viewModel.amount == nil)
            }
            ForEach(viewModel.participantIds, id: \.self) { id in
                HStack {
                    Text(viewModel.name(for: id))
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    TextField("0.000", text: customBinding(for: id))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120)
                        .accessibilityLabel("Amount for \(viewModel.name(for: id))")
                }
                .benahFont(.bodyM)
                .frame(minHeight: 36)
                Divider()
            }
            Text(viewModel.remaining == .zero ? "Balanced" : "Remaining \(viewModel.remaining.formatted())")
                .benahFont(.captionStrong)
                .foregroundStyle(viewModel.remaining == .zero ? Color.benah.success : Color.benah.danger)
        }
        .benahCard()
    }

    private func customBinding(for id: String) -> Binding<String> {
        Binding(get: { viewModel.customTexts[id] ?? "" },
                set: { viewModel.customTexts[id] = $0 })
    }

    // MARK: The button

    private var bottomBar: some View {
        VStack(spacing: Space.s8) {
            if let limit = viewModel.overLimitMessage {
                Text(limit)
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.danger)
            } else if viewModel.isSplit, let reason = viewModel.validationMessage {
                // Says why the button is off.
                Text(reason)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            } else if !viewModel.isSplit {
                Text("You can end it at any time.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Button(buttonTitle) {
                if viewModel.isSplit { reviewing = true } else { send() }
            }
            .buttonStyle(.benah(.primary))
            .disabled(!viewModel.canCreate)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Space.s20)
        .padding(.vertical, Space.s12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.benah.bgCanvas)
    }

    private var buttonTitle: String {
        if viewModel.isSplit { return "Review payment requests" }
        return viewModel.isSaving ? "Creating…" : "Create collection"
    }

    private func send() {
        Task {
            if await viewModel.create() {
                reviewing = false
                toasts.show("\(viewModel.title) created")
                onCreated()
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        // While the review sheet is open it shows its own alert.
        Binding(get: { viewModel.errorMessage != nil && !reviewing },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}
