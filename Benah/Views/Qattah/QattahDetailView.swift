// QattahDetailView.swift
// Tasks Q2–Q5 (Ghufran Shehab): one Qattah.
// Figma: "EqualSplit-TrackingOrganiser", "CustomSplit-TrackingOrganiser",
// "TargetCollection-ProgressHost", "CloseCollection", "TargetCollection-Closed",
// "CollectionInvitationParticipant", "FlexibleCollection-ProgressHost",
// "FlexibleCollection-ParticipantView", "GiveAnotherAmountParticipant".
//
// Changes from testing (5 Dec): undo after "Mark paid", collections hide each person's
// amount from members, centred alerts with Cancel, "Continue collection" when the target
// isn't reached, and paying through the team's payment flow.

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
    @State private var confirmClose = false
    @State private var showContribute = false
    /// Amount typed in the contribute sheet, waiting for the sheet to close.
    @State private var pendingContribution: Money?
    /// Opens the team's payment flow (task P1) full screen.
    @State private var payment: PaymentRequest?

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
        // Change note 2: the undo bar looks like the app's toasts, but sits at the bottom.
        .overlay(alignment: .bottom) {
            if let last = viewModel.lastMarked {
                undoBar(last.userId)
                    .padding(.bottom, 96) // above the floating tab bar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: viewModel.lastMarked?.userId)
        .disabled(viewModel.isWorking)
        // Change notes 5, 6 and 8: a centred alert (no arrow) that always has a way back.
        .alert(closeTitle, isPresented: $confirmClose) {
            Button(isSplit ? "Close Qattah" : "End collection", role: .destructive) {
                Task {
                    await viewModel.close()
                    toasts.show(isSplit ? "Qattah closed" : "Collection ended")
                }
            }
            Button(viewModel.leftToTarget > .zero ? "Continue collection" : "Cancel", role: .cancel) {}
        } message: {
            Text(closeMessage)
        }
        .sheet(isPresented: $showContribute, onDismiss: startContributionPayment) {
            ContributeSheet(qattah: qattah) { amount in
                pendingContribution = amount
            }
        }
        .fullScreenCover(item: $payment) { request in
            PaymentFlowView(request: request) { _ in
                toasts.show("Payment sent")
            }
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: Close / end wording

    private var closeTitle: String {
        isSplit ? "Close this Qattah?" : "End the collection?"
    }

    private var closeMessage: String {
        let after = "Members won't be able to pay or contribute any more."
        if qattah.kind == .target, viewModel.leftToTarget > .zero {
            let goal = (qattah.target ?? .zero).formatted()
            return "\(viewModel.leftToTarget.formatted()) is still needed to reach the \(goal) target. \(after)"
        }
        if qattah.kind == .target {
            return "The target is reached. \(after)"
        }
        return after
    }

    // MARK: Paying (team payment flow, task P1)

    private func payMyShare() {
        payment = .qattahShare(qattah, payerId: viewModel.uid, hostName: viewModel.hostName)
    }

    private func startContributionPayment() {
        guard let amount = pendingContribution else { return }
        pendingContribution = nil
        payment = .qattahContribution(qattah, amount: amount, hostName: viewModel.hostName)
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
                    Text(viewModel.leftToTarget > .zero
                         ? "\(viewModel.leftToTarget.formatted()) to go"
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
                    Button("Pay \(viewModel.myAmountDue.formatted())") { payMyShare() }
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

    // MARK: Undo (change note 2)

    /// Dark pill like the toast ("Reminder sent to…"), with an Undo button.
    private func undoBar(_ userId: String) -> some View {
        HStack(spacing: 10) {
            BenahIconView(.check, size: 20)
                .foregroundStyle(Color(red: 0.49, green: 0.83, blue: 0.65))
                .accessibilityHidden(true)
            Text("\(viewModel.name(for: userId)) marked as paid")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textOnBrand)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo") {
                Task {
                    await viewModel.undoMarkPaid()
                    toasts.show("Undone", tone: .info)
                }
            }
            .buttonStyle(.plain)
            .benahFont(.bodyMStrong)
            .foregroundStyle(Color.benah.textOnBrand)
            .underline()
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, 14)
        .background(Color.benah.bgInverse, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .elevation(.raised)
        .padding(.horizontal, Space.s16)
        .task(id: userId) {
            // The undo choice stays for 8 seconds, then goes away.
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { viewModel.clearUndo() }
        }
    }

    // MARK: People

    /// Collections are voluntary, so only the host sees how much each person gave (change note 3).
    private var showsAmounts: Bool { isSplit || viewModel.isHost }

    private var peopleSection: some View {
        Section {
            ForEach(qattah.participantIds, id: \.self) { id in
                personRow(id)
                    .swipeActions {
                        if viewModel.isHost && viewModel.isOpen && viewModel.unpaidIds.contains(id) {
                            Button("Mark paid") {
                                Task { await viewModel.markPaid(id) }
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
                Text("Contributions are voluntary.")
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
                if isSplit {
                    Text("Share \((qattah.shares[id] ?? .zero).formatted())")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if showsAmounts {
                    Text("Gave \(paid.formatted())")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer()
            if isSplit {
                StatusBadge(qattah.hasPaid(id) ? "Paid" : "Unpaid",
                            tone: qattah.hasPaid(id) ? .success : .danger)
            } else if showsAmounts {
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
/// "Continue" closes the sheet; the payment flow then opens with this amount.
private struct ContributeSheet: View {
    let qattah: Qattah
    let onContinue: (Money) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""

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
                    Text("Contributions are voluntary.")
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
                Button("Continue to pay \((amount ?? .zero).formatted())") {
                    guard let amount else { return }
                    onContinue(amount)
                    dismiss()
                }
                .buttonStyle(.benah(.primary))
                .disabled(!isValid)
                .padding(Space.s20)
                .background(Color.benah.bgCanvas)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Payment request for a contribution

extension PaymentRequest {
    /// A voluntary contribution to a target or flexible collection. The team's builder
    /// `qattahShare` pays a fixed share; this one pays the amount the person chose.
    static func qattahContribution(_ qattah: Qattah, amount: Money, hostName: String) -> PaymentRequest {
        PaymentRequest(
            target: .qattahShare(qattahId: qattah.id),
            module: .qattah,
            icon: qattah.kind.icon,
            title: "\(qattah.title) · contribution",
            detail: qattah.kind == .target ? "Towards \((qattah.target ?? .zero).formatted())" : "Collected by \(hostName)",
            amount: amount,
            breakdown: [.money("Your contribution", amount)],
            paidTo: "\(hostName) · \(qattah.title)",
            successMessage: "Thank you! Your contribution is recorded.",
            groupName: qattah.title,
            notifyUserIds: [qattah.hostId]
        )
    }
}
