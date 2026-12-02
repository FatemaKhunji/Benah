// QattahDetailView.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah.
// Figma: "EqualSplit-TrackingOrganiser", "CustomSplit-TrackingOrganiser",
// "TargetCollection-ProgressHost", "CloseCollection", "TargetCollection-Closed",
// "CollectionInvitationParticipant", "FlexibleCollection-ProgressHost",
// "FlexibleCollection-ParticipantView", "GiveAnotherAmountParticipant".

import SwiftUI

struct QattahDetailView: View {
    let qattahId: String
    let title: String

    @Environment(AppSession.self) private var session
    @State private var viewModel: QattahDetailViewModel?

    var body: some View {
        Group {
            if let viewModel {
                LoadStateView(viewModel.state) { qattah in
                    QattahDetailContent(viewModel: viewModel, qattah: qattah)
                } empty: {
                    EmptyView()
                } loading: {
                    SkeletonList(rows: 2)
                }
            } else {
                SkeletonList(rows: 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .benahScreenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Qattah detail")
        .task(id: qattahId) {
            let model = QattahDetailViewModel(qattahId: qattahId, session: session)
            viewModel = model
            await model.start()
        }
    }
}

private struct QattahDetailContent: View {
    @Bindable var viewModel: QattahDetailViewModel
    let qattah: Qattah

    @Environment(ToastCenter.self) private var toasts
    @State private var confirmPay = false
    @State private var confirmClose = false
    @State private var showContribute = false

    private var isSplit: Bool { qattah.kind == .equal || qattah.kind == .custom }

    var body: some View {
        List {
            summarySection

            if !viewModel.isHost && viewModel.isOpen {
                memberActionSection
            }

            peopleSection

            if viewModel.isHost {
                hostActionSection
            }

            if qattah.status == .closed {
                Section {
                    Label("This Qattah is closed. Payment records stay available.", systemImage: "lock")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 80) } // floating tab bar
        .disabled(viewModel.isWorking)
        .confirmationDialog("Pay \(viewModel.myAmountDue.formatted())?", isPresented: $confirmPay,
                            titleVisibility: .visible) {
            Button("Pay with BenefitPay") {
                Task {
                    if await viewModel.pay(viewModel.myAmountDue) { toasts.show("Payment sent") }
                }
            }
        } message: {
            Text("Payments in Benah are simulated: no real money moves.")
        }
        .confirmationDialog(isSplit ? "Close this Qattah?" : "End the collection?",
                            isPresented: $confirmClose, titleVisibility: .visible) {
            Button(isSplit ? "Close Qattah" : "End collection", role: .destructive) {
                Task {
                    await viewModel.close()
                    toasts.show(isSplit ? "Qattah closed" : "Collection ended")
                }
            }
            Button("Keep collecting", role: .cancel) {}
        } message: {
            Text("Members won't be able to pay or contribute any more. Closing doesn't refund or send any money.")
        }
        .sheet(isPresented: $showContribute) {
            ContributeSheet(qattah: qattah) { amount in
                await viewModel.pay(amount)
            }
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: Summary

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    StatusBadge(qattah.kind.title, tone: .qattah, showsDot: false)
                    Spacer()
                    StatusBadge(statusText, tone: qattah.status == .open ? .success : .neutral)
                }

                switch qattah.kind {
                case .equal, .custom, .itemised:
                    amountLine(big: qattah.collected, caption: "paid of \(qattah.total.formatted())")
                    ProgressView(value: fraction(qattah.collected, of: qattah.total))
                        .tint(Color.benah.qattah)
                case .target:
                    let goal = qattah.target ?? .zero
                    amountLine(big: qattah.collected, caption: "collected of \(goal.formatted())")
                    ProgressView(value: fraction(qattah.collected, of: goal))
                        .tint(Color.benah.qattah)
                    Text(goal > qattah.collected
                         ? "\((goal - qattah.collected).formatted()) to go"
                         : "Target reached")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                case .flexible:
                    amountLine(big: qattah.collected, caption: "collected · no target")
                }
            }
            .padding(.vertical, Space.s4)
        }
    }

    private func amountLine(big: Money, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(big.formatted())
                .benahFont(.amountL)
                .foregroundStyle(Color.benah.textPrimary)
            Text(caption)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        switch qattah.status {
        case .open: "Open"
        case .closed: "Closed"
        case .voting: "Voting"
        case .finalised: "Finalised"
        }
    }

    private func fraction(_ part: Money, of whole: Money) -> Double {
        guard whole.fils > 0 else { return 0 }
        return min(1, Double(part.fils) / Double(whole.fils))
    }

    // MARK: Member

    @ViewBuilder
    private var memberActionSection: some View {
        if isSplit {
            Section("Your share") {
                LabeledContent("Your share", value: (qattah.shares[viewModel.uid] ?? .zero).formatted())
                if viewModel.myAmountDue > .zero {
                    Button("Pay \(viewModel.myAmountDue.formatted())") { confirmPay = true }
                        .buttonStyle(.benah(.primary))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                } else {
                    Label("You've paid", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.benah.success)
                }
            }
        } else if qattah.kind == .target || qattah.kind == .flexible {
            Section("Your contribution") {
                LabeledContent("You gave", value: (qattah.paid[viewModel.uid] ?? .zero).formatted())
                Button((qattah.paid[viewModel.uid] ?? .zero) > .zero ? "Give another amount" : "Contribute") {
                    showContribute = true
                }
                .buttonStyle(.benah(.primary))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    // MARK: People

    private var peopleSection: some View {
        Section {
            ForEach(qattah.participantIds, id: \.self) { id in
                personRow(id)
                    .swipeActions {
                        if viewModel.isHost && viewModel.isOpen && viewModel.unpaidIds.contains(id) {
                            Button("Mark paid") {
                                Task {
                                    await viewModel.markPaid(id)
                                    toasts.show("Marked as paid")
                                }
                            }
                            .tint(Color.benah.success)
                        }
                    }
            }
        } header: {
            Text("People (\(qattah.participantIds.count))")
        } footer: {
            if viewModel.isHost && isSplit && viewModel.isOpen {
                Text("Swipe left on a person to mark a cash payment.")
            } else if !isSplit {
                Text("Contributions are voluntary: \"Not yet\" doesn't mean someone owes money.")
            }
        }
    }

    private func personRow(_ id: String) -> some View {
        let name = viewModel.name(for: id)
        let paid = qattah.paid[id] ?? .zero
        return HStack(spacing: Space.s12) {
            AvatarView(initials: name.initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(id == qattah.hostId ? "\(name) · host" : name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(isSplit ? "Share \((qattah.shares[id] ?? .zero).formatted())" : "Gave \(paid.formatted())")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
            if isSplit {
                StatusBadge(qattah.hasPaid(id) ? "Paid" : "Unpaid",
                            tone: qattah.hasPaid(id) ? .success : .danger)
            } else {
                StatusBadge(paid > .zero ? "Gave" : "Not yet",
                            tone: paid > .zero ? .success : .neutral)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Host

    private var hostActionSection: some View {
        Section("Manage") {
            if isSplit {
                Button("Remind unpaid members (\(viewModel.unpaidIds.count))") {
                    Task {
                        if let text = await viewModel.remindUnpaid() { toasts.show(text) }
                    }
                }
                .disabled(viewModel.unpaidIds.isEmpty || !viewModel.isOpen)
            }
            if !isSplit && viewModel.isOpen {
                Button("Contribute yourself") { showContribute = true }
            }
            Button(isSplit ? "Close Qattah" : "End collection", role: .destructive) {
                confirmClose = true
            }
            .disabled(!viewModel.isOpen)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}

// MARK: - Contribute sheet (Q4, Q5)

/// Enter any amount for a target or flexible collection. Figma: "GiveAnotherAmountParticipant".
private struct ContributeSheet: View {
    let qattah: Qattah
    let onPay: (Money) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var amountText = ""
    @State private var isPaying = false

    private var amount: Money? { Money(text: amountText) }
    private var isValid: Bool { (amount ?? .zero) > .zero }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("BHD")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textSecondary)
                        TextField("0.000", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Amount")
                    }
                } header: {
                    Text("How much would you like to give?")
                } footer: {
                    Text("Contributions are voluntary. Payments in Benah are simulated: no real money moves.")
                }

                if let target = qattah.target {
                    Section {
                        LabeledContent("Collected so far", value: qattah.collected.formatted())
                        LabeledContent("Target", value: target.formatted())
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .benahScreenBackground()
            .navigationTitle(qattah.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(isPaying ? "Paying…" : "Pay \((amount ?? .zero).formatted())") {
                    guard let amount else { return }
                    Task {
                        isPaying = true
                        let ok = await onPay(amount)
                        isPaying = false
                        if ok {
                            toasts.show("Thank you! \(amount.formatted()) given")
                            dismiss()
                        }
                    }
                }
                .buttonStyle(.benah(.primary))
                .disabled(!isValid || isPaying)
                .padding(Space.s20)
                .background(Color.benah.bgCanvas)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
