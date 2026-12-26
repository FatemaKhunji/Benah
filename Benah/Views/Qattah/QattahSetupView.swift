// QattahSetupView.swift
// Tasks Q2–Q5 (Ghufran Shehab): the setup form for a new Qattah.
// Figma: "EqualSplit-Setup", "CustomSplit-NotBalanced" / "CustomSplit-Balanced",
// "TargetCollection-Setup", "FlexibleCollection-Setup".
//
// One form serves all five kinds; sections appear only for the kinds that need them.
// Receipt (R1–R4) has its own screen: ReceiptSetupForm.

import SwiftUI

struct QattahSetupView: View {
    let kind: Qattah.Kind
    /// Called after the Qattah is saved, to go back to the Qattah home.
    var onCreated: () -> Void

    @Environment(AppSession.self) private var session
    @State private var viewModel: QattahSetupViewModel?

    var body: some View {
        Group {
            if let viewModel, kind == .itemised {
                ReceiptSetupForm(viewModel: viewModel, onCreated: onCreated)
            } else if let viewModel {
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
    }
    @FocusState private var focus: Field?

    var body: some View {
        Form {
            Section("Details") {
                TextField("Name, e.g. Eid weekend villa", text: $viewModel.title)
                    .textInputAutocapitalization(.sentences)
                    .focused($focus, equals: .name)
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
        .alert("Couldn't save", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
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
        default: "Create collection"
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}
