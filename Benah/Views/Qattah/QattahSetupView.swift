// QattahSetupView.swift
// Tasks Q2–Q5 (Ghufran Shehab): the setup form for a new Qattah.
// Figma: "EqualSplit-Setup", "CustomSplit-NotBalanced" / "CustomSplit-Balanced",
// "TargetCollection-Setup", "FlexibleCollection-Setup".
//
// One form serves all four kinds; sections appear only for the kinds that need them.

import SwiftUI

struct QattahSetupView: View {
    let kind: Qattah.Kind
    /// Called after the Qattah is saved, to close the whole "New Qattah" sheet.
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
            await model.loadPeople()
        }
    }
}

private struct QattahSetupForm: View {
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
            case .target, .flexible: contributionNote
            case .itemised: EmptyView()
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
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
            if viewModel.isLoadingPeople {
                ProgressView()
            } else {
                QattahPeoplePicker(users: viewModel.users,
                                   selected: $viewModel.selectedIds,
                                   myInitials: session.currentUser?.initials ?? "?")
                    .focused($focus, equals: .search)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        } header: {
            HStack {
                Text("People")
                Spacer()
                Text("\(viewModel.participantIds.count) chosen")
            }
        } footer: {
            Text("You're always included.")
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

    private var customAmounts: some View {
        Section {
            Button("Start with equal shares") { viewModel.startWithEqualShares() }
                .disabled(viewModel.amount == nil || viewModel.selectedIds.isEmpty)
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
            Text("Amounts")
        } footer: {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Allocated \(viewModel.allocated.formatted()) of \((viewModel.amount ?? .zero).formatted())")
                Text(viewModel.remaining == .zero ? "Balanced" : "Remaining \(viewModel.remaining.formatted())")
                    .foregroundStyle(viewModel.remaining == .zero ? Color.benah.success : Color.benah.danger)
            }
            .benahFont(.caption)
        }
    }

    private func customBinding(for id: String) -> Binding<String> {
        Binding(get: { viewModel.customTexts[id] ?? "" },
                set: { viewModel.customTexts[id] = $0 })
    }

    // MARK: Target / flexible (Q4, Q5)

    private var contributionNote: some View {
        Section {
            Label {
                Text(viewModel.kind == .target
                     ? "Members give what they want until the target is reached. You can end the collection at any time."
                     : "No target: each person chooses what to give. You can end the collection at any time.")
                    .benahFont(.bodyM)
            } icon: {
                BenahIconView(.info, size: 18).foregroundStyle(Color.benah.info)
            }
        }
    }

    // MARK: Create button

    private var createBar: some View {
        VStack(spacing: Space.s8) {
            if let message = hint {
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

    /// The sentence above the button. While typing, it talks about the field you're in;
    /// otherwise it says what is still missing (change note 7).
    private var hint: String? {
        switch focus {
        case .name:
            return "What's it for? Give it a name."
        case .amount:
            return viewModel.kind == .target ? "What's the target amount?" : "What's the amount?"
        case .search:
            return "Who's included? Search by name or number."
        case .custom(let id):
            let left = viewModel.remaining
            let who = id == viewModel.hostId ? "you" : viewModel.name(for: id)
            if left == .zero { return "How much does \(who) pay? The amounts add up." }
            if left > .zero { return "How much does \(who) pay? \(left.formatted()) left." }
            let over = Money(fils: -left.fils)
            return "How much does \(who) pay? \(over.formatted()) over the total."
        case nil:
            return viewModel.validationMessage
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

#Preview {
    NavigationStack {
        QattahSetupView(kind: .custom) {}
    }
    .environment(AppSession.preview)
    .environment(ToastCenter())
}
