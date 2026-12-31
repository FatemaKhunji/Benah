// QattahSetupView.swift
// Tasks Q2–Q5 and R1–R2 (Ghufran Shehab): the "New Qattah" page.
//
// One page serves every type, top to bottom:
//   1. what it is (icon, name, one line)
//   2. its name
//   3. the amount, with "Scan receipt" for the two splits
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
    @State private var confirmRemoveReceipt = false

    var body: some View {
        ScrollViewReader { page in
            form.safeAreaInset(edge: .bottom) { bottomBar(page) }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                hero
                BenahTextField(label: viewModel.isSplit ? "Name" : "Collection name", text: $viewModel.title,
                               placeholder: viewModel.isSplit ? "e.g. Friday dinner" : "e.g. Sara's birthday gift",
                               error: viewModel.titleError)
                    .id(QattahSetupViewModel.Part.name)
                if viewModel.kind != .flexible { amountCard.id(QattahSetupViewModel.Part.amount) }
                QattahParticipantsCard(viewModel: viewModel).id(QattahSetupViewModel.Part.people)
                if viewModel.byItems {
                    ReceiptItemsCard(viewModel: viewModel).id(QattahSetupViewModel.Part.items)
                } else if viewModel.kind == .custom, !viewModel.selectedIds.isEmpty {
                    QattahCustomAmounts(viewModel: viewModel).id(QattahSetupViewModel.Part.amounts)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
        .sheet(isPresented: $reviewing) {
            QattahReviewSheet(viewModel: viewModel) { send() }
        }
        .alert("Remove the receipt?", isPresented: $confirmRemoveReceipt) {
            Button("Remove", role: .destructive) { removeReceipt() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The amount and everything read from the receipt go away.")
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: 1. What it is

    private var hero: some View {
        QattahHero(icon: viewModel.savedKind.icon, title: viewModel.savedKind.headline,
                   subtitle: viewModel.savedKind.explanation)
    }

    // MARK: 3. The amount

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            // The same field before and after a scan. When everyone picks items it shows what
            // the items below add up to, so it can't be typed in.
            BenahMoneyField(label: viewModel.amountLabel,
                            text: viewModel.byItems ? .constant(viewModel.receiptTotal.plainText) : $viewModel.amountText,
                            error: viewModel.amountError)
                .allowsHitTesting(!viewModel.byItems)
            if let items = viewModel.amountMismatch {
                QattahFieldError(text: "The scanned items add up to \(items.formatted()). Check the total.")
            }
            if viewModel.totalNotFound, !viewModel.byItems {
                QattahFieldError(text: "Couldn't find the receipt's total. Check this amount.")
            }
            if viewModel.isSplit {
                if let tip = viewModel.photoTip {
                    ReceiptPhotoTipCard(tip: tip, isSecondTry: viewModel.photoTipCount > 1, hasItems: viewModel.byItems) {
                        withAnimation { viewModel.dismissPhotoTip() }
                    }
                    .id(viewModel.photoTipCount)
                }
                HStack {
                    ReceiptScanButton(viewModel: viewModel)
                    Spacer()
                    if !viewModel.items.isEmpty || viewModel.byItems {
                        Button("Remove") { confirmRemoveReceipt = true }
                            .benahFont(.labelM)
                            .foregroundStyle(Color.benah.danger)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Remove the receipt")
                    }
                }
            }
        }
        .benahCard()
    }

    // MARK: The button

    /// Always on: with something missing, a tap turns those fields red and goes to the first one.
    private func bottomBar(_ page: ScrollViewProxy) -> some View {
        VStack(spacing: Space.s8) {
            if !viewModel.isSplit {
                Text("Everyone gets an invitation to accept or decline first.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Button(buttonTitle) {
                guard viewModel.check() else {
                    if let part = viewModel.firstProblem { withAnimation { page.scrollTo(part, anchor: .center) } }
                    UIAccessibility.post(notification: .announcement, argument: viewModel.validationMessage ?? "")
                    return
                }
                if viewModel.isSplit { reviewing = true } else { send() }
            }
            .buttonStyle(.benah(.primary))
            .disabled(viewModel.isSaving)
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

    private func removeReceipt() {
        let receipt = viewModel.removeReceipt(), toasts = toasts
        toasts.show("Receipt removed") {
            if viewModel.putBack(receipt) { toasts.show("The receipt is back", tone: .info) }
            else { toasts.show("Can't undo: something else was entered since.", tone: .danger) }
        }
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

// MARK: - Custom split: an amount per person (Q3)

/// Also used by "Edit people".
struct QattahCustomAmounts: View {
    @Bindable var viewModel: QattahSetupViewModel

    var body: some View {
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
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    MoneyKeypadField(label: "Amount for \(viewModel.name(for: id))", text: amount(of: id), alignment: .right)
                        .frame(width: 120)
                        .padding(.horizontal, Space.s8)
                        .frame(minHeight: 36)
                        .qattahErrorBorder(viewModel.isInvalidShare(id), radius: Radius.sm)
                }
                .frame(minHeight: 36)
                Divider()
            }
            if let error = viewModel.sharesError {
                QattahFieldError(text: error)
            } else {
                Text(viewModel.remaining == .zero ? "Balanced" : "Remaining \(viewModel.remaining.formatted())")
                    .benahFont(.captionStrong)
                    .foregroundStyle(viewModel.remaining == .zero ? Color.benah.success : Color.benah.textSecondary)
            }
        }
        .benahCard()
        .qattahErrorBorder(viewModel.sharesError != nil, radius: Radius.lg)
    }

    private func amount(of id: String) -> Binding<String> {
        Binding(get: { viewModel.customTexts[id] ?? "" },
                set: { viewModel.customTexts[id] = $0 })
    }
}
