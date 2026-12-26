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
        // The saved name once loaded (a notification only knows the id).
        .navigationTitle(viewModel?.qattah?.title ?? title)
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
    /// Opens the simulated payment sheet (P1): a fixed share, or a contribution (amount typed).
    @State private var paying: PayKind?

    private enum PayKind: String, Identifiable {
        case share, contribution
        var id: String { rawValue }
    }

    /// Everyone owes a set share: equal, custom, or a receipt (itemised) bill.
    private var isSplit: Bool { qattah.kind == .equal || qattah.kind == .custom || qattah.kind == .itemised }
    /// A receipt whose items are still being ticked (no shares yet).
    private var isPicking: Bool { qattah.isPicking }
    @State private var confirmFinalise = false
    /// Some items have no ticks: the host decides about each before finalising.
    @State private var choosingUnclaimed = false
    /// Finalised once the sheet is gone, so an error can still show its alert.
    @State private var chosen: [String: Qattah.UnclaimedChoice]?

    var body: some View {
        List {
            // Closed: said first, before anything else.
            if qattah.status == .closed {
                Section {
                    Label("This Qattah is closed. Payment records stay available.", systemImage: "lock.fill")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }

            summarySection

            if qattah.kind == .itemised {
                itemsSection
            }

            peopleSection

            if !viewModel.isHost && viewModel.isOpen && !isPicking {
                memberActionSection
            }

            if viewModel.isHost {
                hostActionSection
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
        .sheet(item: $paying) { kind in
            SimulatedPaySheet(
                title: kind == .share ? "Pay your share" : "Contribute",
                paidTo: "\(viewModel.hostName == "yourself" ? "You" : viewModel.hostName) · \(qattah.title)",
                amount: kind == .share ? viewModel.myAmountDue : nil,
                amountNote: qattah.kind == .target && viewModel.leftToTarget > .zero
                    ? "\(viewModel.leftToTarget.formatted()) still needed. Give any amount you like."
                    : "Give any amount you like.",
                stillNeeded: qattah.kind == .target ? viewModel.leftToTarget : nil
            ) { amount, method in
                try await QattahPaymentService(session: viewModel.session).pay(amount, into: qattah.id, method: method)
            }
        }
        .alert("Finalise the receipt?", isPresented: $confirmFinalise) {
            Button("Finalise") { finalise([:]) }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("Everyone's share is worked out from their ticks and they're asked to pay.")
        }
        .sheet(isPresented: $choosingUnclaimed, onDismiss: {
            if let chosen { finalise(chosen) }
            chosen = nil
        }) {
            UnclaimedItemsSheet(viewModel: viewModel) { chosen = $0 }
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

    // MARK: Summary

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s12) {
                switch qattah.kind {
                case .itemised where isPicking:
                    let ticked = qattah.items.count - qattah.unpickedItems.count
                    amountLine(big: qattah.total,
                               caption: "receipt total · \(ticked) of \(qattah.items.count) items ticked")
                case .equal, .custom, .itemised:
                    amountLine(big: qattah.collected, caption: "paid of \(qattah.total.formatted())")
                    ProgressView(value: fraction(qattah.collected, of: qattah.total))
                        .tint(Color.benah.qattah)
                        .accessibilityLabel("Paid so far")
                        .accessibilityValue("\(qattah.collected.formatted()) of \(qattah.total.formatted())")
                case .target:
                    let goal = qattah.target ?? .zero
                    amountLine(big: qattah.collected, caption: "collected of \(goal.formatted())")
                    ProgressView(value: fraction(qattah.collected, of: goal))
                        .tint(Color.benah.qattah)
                        .accessibilityLabel("Collected so far")
                        .accessibilityValue("\(qattah.collected.formatted()) of \(goal.formatted())")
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

    /// The amount on the left and the type badge on the right, in one row so they never overlap.
    private func amountLine(big: Money, caption: String) -> some View {
        HStack(alignment: .top, spacing: Space.s8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(big.formatted())
                    .benahFont(.amountL)
                    .foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s8)
            StatusBadge(qattah.kind.title, tone: .qattah, showsDot: false)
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
                if !(viewModel.myAmountDue > .zero) {
                    Label("You've paid", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.benah.success)
                }
            }
            if viewModel.myAmountDue > .zero {
                Section {
                    Button("Pay \(viewModel.myAmountDue.formatted())") { paying = .share }
                        .buttonStyle(.benah(.primary))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
        } else if qattah.kind == .target || qattah.kind == .flexible {
            Section("Your contribution") {
                LabeledContent("You gave", value: (qattah.paid[viewModel.uid] ?? .zero).formatted())
            }
            Section {
                Button((qattah.paid[viewModel.uid] ?? .zero) > .zero ? "Give another amount" : "Contribute") {
                    paying = .contribution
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
                    // If it couldn't be undone, the error alert explains why instead.
                    if viewModel.errorMessage == nil { toasts.show("Undone", tone: .info) }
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

    /// Splits: who still has to pay comes first (the host keeps the top), then the rest
    /// in their original order.
    private var orderedPeople: [String] {
        guard isSplit else { return qattah.participantIds }
        let unpaid = qattah.participantIds.filter { $0 != qattah.hostId && !qattah.hasPaid($0) }
        let rest = qattah.participantIds.filter { !unpaid.contains($0) && $0 != qattah.hostId }
        return [qattah.hostId] + unpaid + rest
    }

    private var peopleSection: some View {
        Section {
            ForEach(orderedPeople, id: \.self) { id in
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
            if isPicking {
                Text("Everyone ticks the items they had, then the host finalises.")
            } else if viewModel.isHost && isSplit && viewModel.isOpen {
                Text("Swipe left on a person to mark a cash payment.")
            } else if !isSplit {
                Text("Contributions are voluntary.")
            }
        }
    }

    // MARK: Receipt items (R3)

    /// The receipt's lines. While ticking: tap a line you had. After finalising: who had what.
    private var itemsSection: some View {
        Section {
            ForEach(qattah.items) { item in
                let pickers = qattah.pickers(of: item.id)
                let mine = viewModel.myPicks.contains(item.id)
                Button {
                    Task { await viewModel.togglePick(item.id) }
                } label: {
                    HStack(spacing: Space.s12) {
                        if isPicking {
                            Image(systemName: mine ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(mine ? Color.benah.qattah : Color.benah.textTertiary)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textPrimary)
                            if item.quantity > 1 {
                                Text("\(item.quantity) × \(item.unitPrice.formatted())")
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                            Text(whoHad(item, pickers: pickers))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        Text(item.lineTotal.formatted())
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isPicking || !viewModel.isOpen)
                .accessibilityAddTraits(mine ? .isSelected : [])
            }
            if qattah.extras > .zero {
                LabeledContent(qattah.includedVat > .zero ? "Service" : "VAT and service", value: qattah.extras.formatted())
                    .benahFont(.bodyM)
            }
            if qattah.includedVat > .zero {
                LabeledContent("VAT (already in the prices)", value: qattah.includedVat.formatted())
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if qattah.discount > .zero {
                LabeledContent("Discount", value: "- \(qattah.discount.formatted())")
                    .benahFont(.bodyM)
            }
            if !qattah.excludedItems.isEmpty, qattah.billTotal > qattah.total {
                LabeledContent("Left out", value: "- \((qattah.billTotal - qattah.total).formatted())")
                    .benahFont(.bodyM)
            }
            LabeledContent("Total") {
                Text(qattah.total.formatted()).benahFont(.bodyMStrong)
            }
        } header: {
            Text(isPicking ? "Tick what you had" : "Receipt")
        } footer: {
            if isPicking {
                Text(viewModel.myPicks.isEmpty
                     ? "Tap the items you had. Shared a dish? Everyone who ticks it splits it."
                     : "Your items come to about \(viewModel.myEstimate.formatted()), with your part of VAT, service and discount.")
            }
        }
    }

    private func whoHad(_ item: ReceiptItem, pickers: [String]) -> String {
        if qattah.excludedItems.contains(item.id) { return "Left out" }
        if pickers.isEmpty { return isPicking ? "Nobody yet" : "Shared by everyone" }
        return pickers.map { viewModel.name(for: $0) }.joined(separator: ", ")
    }

    private func finalise(_ choices: [String: Qattah.UnclaimedChoice]) {
        Task {
            await viewModel.finalise(choices)
            if viewModel.errorMessage == nil { toasts.show("Shares sent") }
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
                if isPicking {
                    let count = qattah.claims[id]?.count ?? 0
                    Text(count == 0 ? "Hasn't ticked anything yet" : "Ticked \(count) item\(count == 1 ? "" : "s")")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if isSplit {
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
            if isPicking {
                EmptyView()
            } else if isSplit {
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
            if isPicking && viewModel.isOpen {
                Button("Finalise and ask for payment") {
                    if qattah.unpickedItems.isEmpty { confirmFinalise = true } else { choosingUnclaimed = true }
                }
                    .disabled(qattah.items.isEmpty)
            }
            if isSplit && !isPicking {
                Button("Remind unpaid members (\(viewModel.unpaidIds.count))") {
                    Task {
                        if let text = await viewModel.remindUnpaid() { toasts.show(text) }
                    }
                }
                .disabled(viewModel.unpaidIds.isEmpty || !viewModel.isOpen || viewModel.nextReminder != nil)
                // Once an hour at most, so members aren't flooded.
                if let next = viewModel.nextReminder, viewModel.isOpen, !viewModel.unpaidIds.isEmpty {
                    Text("Reminder sent. You can remind again at \(next.formatted(date: .omitted, time: .shortened)).")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            if !isSplit && viewModel.isOpen {
                Button("Contribute") { paying = .contribution }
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
