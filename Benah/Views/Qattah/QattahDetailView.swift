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
    /// Opens the simulated payment sheet (P1): a fixed share, or a contribution (amount typed).
    @State private var paying: PayKind?

    private enum PayKind: String, Identifiable {
        case share, contribution
        var id: String { rawValue }
    }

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
        .sheet(item: $paying) { kind in
            SimulatedPaySheet(
                title: kind == .share ? "Pay your share" : "Contribute",
                paidTo: "\(viewModel.hostName == "yourself" ? "You" : viewModel.hostName) · \(qattah.title)",
                amount: kind == .share ? viewModel.myAmountDue : nil,
                amountNote: qattah.kind == .target && viewModel.leftToTarget > .zero
                    ? "\(viewModel.leftToTarget.formatted()) still needed. Give any amount you like."
                    : "Give any amount you like."
            ) { amount, method in
                try await QattahPaymentService(session: viewModel.session).pay(amount, into: qattah.id, method: method)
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

    // MARK: Summary

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    // One sign, in place of the type name: the host sees Open / Closed,
                    // a member sees whether they've paid.
                    if viewModel.isHost {
                        StatusBadge(statusText, tone: qattah.status == .open ? .success : .neutral)
                    } else {
                        StatusBadge(myPaidText, tone: myPaidTone)
                    }
                    Spacer()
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

    private var iPaid: Bool {
        isSplit ? qattah.hasPaid(viewModel.uid) : (qattah.paid[viewModel.uid] ?? .zero) > .zero
    }

    private var myPaidText: String { iPaid ? "Paid" : (isSplit ? "Unpaid" : "Not paid yet") }

    private var myPaidTone: BadgeTone { iPaid ? .success : (isSplit ? .danger : .neutral) }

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
                    Button("Pay \(viewModel.myAmountDue.formatted())") { paying = .share }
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
                Button("Contribute yourself") { paying = .contribution }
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
