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
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: QattahDetailViewModel?
    @State private var showReport = false
    @State private var showEditPeople = false
    @State private var confirmLeave = false
    @State private var showRules = false

    var body: some View {
        Group {
            if let viewModel {
                LoadStateView(viewModel.state) { qattah in
                    if qattah.isInvited(viewModel.uid) {
                        QattahInvitationView(qattah: qattah, hostName: viewModel.hostName)
                    } else {
                        QattahDetailContent(viewModel: viewModel, qattah: viewModel.showing(qattah))
                    }
                } empty: {
                    EmptyView()
                } loading: {
                    QattahDetailSkeleton()
                }
            } else {
                QattahDetailSkeleton()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // An administrator is looking at this group (task X2).
        .safeAreaInset(edge: .top, spacing: 0) { GroupReviewBanner(groupId: qattahId) }
        .benahScreenBackground()
        // Its own name is the big title on the page, once loaded.
        .navigationTitle(viewModel?.qattah == nil ? title : "Qattah")
        .navigationBarTitleDisplayMode(.inline)
        // Solid bar so the page doesn't scroll under the title (like the Jam'iya page).
        .toolbarBackground(Color.benah.bgCanvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            if viewModel?.qattah != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let viewModel { menuItems(viewModel) }
                        Button { showRules = true } label: { Label("Qattah rules", systemImage: "list.bullet.clipboard") }
                        // Not while I'm only invited: there's nothing to mute yet.
                        if let viewModel, let qattah = viewModel.qattah, !qattah.isInvited(viewModel.uid) {
                            MuteMenuItem(groupId: qattah.id, groupName: qattah.title, session: session, toasts: toasts)
                        }
                        ReportProblemMenuItem(isPresented: $showReport)
                        if let viewModel, viewModel.canLeave {
                            Button(role: .destructive) {
                                // A payment waits for the host: say so instead of asking.
                                if let problem = viewModel.leaveProblem { viewModel.errorMessage = problem } else { confirmLeave = true }
                            } label: {
                                Label("Leave Qattah", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        }
                    } label: {
                        BenahIconView(.more, size: 18)
                    }
                    .accessibilityLabel("More options")
                }
            }
        }
        .sheet(isPresented: $showReport) {
            if let qattah = viewModel?.qattah {
                ReportProblemView(groupId: qattah.id, groupName: qattah.title, module: .qattah,
                                  memberIds: [qattah.hostId] + qattah.participantIds.filter { $0 != qattah.hostId })
            }
        }
        .sheet(isPresented: $showRules) { GroupRulesSheet(module: .qattah) }
        .sheet(isPresented: $showEditPeople) {
            if let viewModel, let qattah = viewModel.qattah {
                QattahEditPeopleSheet(detail: viewModel, qattah: qattah)
            }
        }
        .alert("Leave Qattah?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive) { Task { await leave() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(viewModel?.leavingNote ?? "")
        }
        .trackScreen("Qattah detail")
        .task(id: qattahId) {
            let model = QattahDetailViewModel(qattahId: qattahId, session: session)
            viewModel = model
            await model.start()
        }
    }

    // MARK: ⋯

    @ViewBuilder
    private func menuItems(_ viewModel: QattahDetailViewModel) -> some View {
        // Splits only, and only while someone still has to pay.
        if viewModel.isHost, viewModel.isOpen, !viewModel.unpaidIds.isEmpty {
            Button {
                Task { if let text = await viewModel.remind() { toasts.show(text, reduceMotion: reduceMotion) } }
            } label: {
                Label("Remind all", systemImage: "bell.badge")
            }
            // Off for an hour once everyone was reminded.
            .disabled(viewModel.remindableIds.isEmpty || viewModel.isWorking || !Connectivity.shared.isOnline)
        }
        // Until someone else has paid.
        if viewModel.isHost, viewModel.qattah?.canEditPeople == true {
            Button { showEditPeople = true } label: { Label("Edit people", systemImage: "person.2") }
                .disabled(session.isLimited)
        }
        if viewModel.canHideAmount {
            let hides = viewModel.hidesMyAmount
            Button {
                Task { if let text = await viewModel.setHidesMyAmount(!hides) { toasts.show(text, reduceMotion: reduceMotion) } }
            } label: {
                Label(hides ? "Show my contribution amount" : "Hide my contribution amount",
                      systemImage: hides ? "eye" : "eye.slash")
            }
        }
    }

    private func leave() async {
        guard let viewModel, let title = viewModel.qattah?.title, await viewModel.leave() else { return }
        // This page is gone by the time Undo is tapped: the service and the toasts aren't.
        let service = QattahInvitationService(session: session), id = qattahId, toasts = toasts
        dismiss()
        toasts.show("You left \(title)", reduceMotion: reduceMotion) {
            do {
                try await service.undoLeave(id)
                toasts.show("You're back in \(title)", tone: .info)
            } catch {
                toasts.show("Couldn't undo it. Ask the host to invite you again.", tone: .danger)
            }
        }
    }
}

private struct QattahDetailContent: View {
    @Bindable var viewModel: QattahDetailViewModel
    let qattah: Qattah

    @Environment(ToastCenter.self) private var toasts
    @State private var confirmClose = false
    @State private var confirmAsk = false
    /// Opens the simulated payment sheet (P1): a fixed share, or a contribution (amount typed).
    @State private var paying: PayKind?
    /// A payment the host is checking (opens the "Confirm payment" screen).
    @State private var checking: QattahPayment?
    @State private var showMyPayment = false
    /// Report a problem about one payment (from the payer's or the host's payment sheet).
    @State private var reportingPayment: QattahPayment?
    /// Host: a payment that was marked as paid by mistake, to report.
    @State private var reportingReceipt: PaymentRecord?
    /// Host: the paid person whose payment is open.
    @State private var openPaid: PaidPerson?
    /// A receipt: the step that shows my items before I pay (or, for the host, confirm them).
    @State private var confirmingItems = false
    /// The person whose row is slid open, and where its ••• is on the screen.
    @State private var swiped: String?
    /// About to be removed, while the confirmation is showing.
    @State private var removing: String?

    private struct PaidPerson: Identifiable { let id: String }

    private enum PayKind: String, Identifiable {
        case share, contribution, choice
        var id: String { rawValue }
    }

    /// Everyone owes a set share: equal, custom, or a receipt (itemised) bill.
    private var isSplit: Bool { qattah.kind == .equal || qattah.kind == .custom || qattah.kind == .itemised }
    /// A receipt where each person chooses what they had and pays for it.
    private var isPicking: Bool { qattah.isPicking }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                hero
                // Closed: said before anything else.
                if qattah.status == .closed {
                    Label("This Qattah is closed. Payment records stay available.", systemImage: "lock.fill")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textSecondary)
                        .benahCard()
                }
                if qattah.mustAnswerClose(viewModel.uid) { closeRequestCard }
                summaryCard
                if let code = viewModel.joinCode {
                    JoinCodeRow(code: code, color: Color.benah.qattah, shareText: shareText(code))
                }
                if !viewModel.paymentsToCheck.isEmpty { paymentsToCheckCard }
                if viewModel.myWaitingPayment != nil || viewModel.myRefusedPayment != nil { myPaymentCard }
                if qattah.kind == .itemised {
                    itemsCard
                }
                peopleCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            // A tap anywhere else closes the open row, and still does what it does there.
            .closesOpenRow($swiped)
        }
        .closesOpenRowOnScroll($swiped)
        .task(id: viewModel.isHost) { await viewModel.followReminders() }
        .task(id: viewModel.isHost) { await viewModel.addJoinCodeIfMissing() }
        .alert("Remove \(viewModel.name(for: removing ?? ""))?",
               isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { id in
            Button("Remove", role: .destructive) {
                let name = viewModel.name(for: id)
                Task { if await viewModel.remove(id) { toasts.showPeopleChange(viewModel, "\(name) removed") } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(viewModel.removingNote([id]))
        }
        // Change note 2: the undo bar looks like the app's toasts, but sits at the bottom.
        .overlay(alignment: .bottom) {
            if let last = viewModel.lastMarked {
                undoBar(last.userId)
                    .padding(.bottom, Space.s12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: viewModel.lastMarked?.userId)
        // Undo is gone with this page or the app: save the cash now, don't wait for the timer.
        .onDisappear {
            Task {
                await viewModel.saveCash()
                // This page can't show its alert any more.
                if let problem = viewModel.errorMessage { toasts.show(problem, tone: .danger) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            Task { await viewModel.saveCash() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasActions {
                BottomActionBar {
                    actions.frame(maxWidth: 600) // stays readable on iPad
                }
            }
        }
        .disabled(viewModel.isWorking)
        // Change notes 5, 6 and 8: a centred alert (no arrow) that always has a way back.
        .alert(closeTitle, isPresented: $confirmClose) {
            Button(isSplit ? "Close Qattah" : "End collection", role: .destructive) {
                Task {
                    if await viewModel.close() {
                        toasts.show(isSplit ? "Qattah closed" : "Collection ended")
                    }
                }
            }
            Button(viewModel.leftToTarget > .zero ? "Continue collection" : "Cancel", role: .cancel) {}
        } message: {
            Text(closeMessage)
        }
        .alert("Ask to close?", isPresented: $confirmAsk) {
            Button("Ask") {
                Task { if let text = await viewModel.askToClose() { toasts.show(text) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(viewModel.stillToAgreeNames) paid, so they need to agree. It closes by itself once they all do.")
        }
        .sheet(isPresented: $confirmingItems) {
            let cost = viewModel.myChoiceCost
            if viewModel.isHost {
                QattahConfirmItemsSheet(lines: qattah.pickedLines(from: viewModel.myChoice),
                                        totalLabel: "Your items", total: cost.share, buttonTitle: "Confirm") {
                    confirmingItems = false
                    Task { if await viewModel.confirmChoice() { toasts.show("Your items are confirmed") } }
                }
            } else {
                // Paying again lists only the new items, not the ones already paid for.
                QattahConfirmItemsSheet(lines: qattah.pickedLines(adding: viewModel.myChoice, for: viewModel.uid),
                                        totalLabel: "To pay", total: cost.due, buttonTitle: "Confirm and continue") {
                    confirmingItems = false
                    Task {
                        // Keep my items first, so the host can't pick them while I pay.
                        // From then on items can be added, not taken back.
                        guard await viewModel.reserveChoice() else { return }
                        viewModel.lockChoice()
                        // The pay sheet opens once this one has closed.
                        try? await Task.sleep(for: .milliseconds(450))
                        paying = .choice
                    }
                }
            }
        }
        .sheet(item: $paying) { kind in
            if kind == .contribution && viewModel.isHost {
                // The host holds the money: no method, no proof, nobody to confirm it.
                QattahHostAddSheet(qattah: qattah, stillNeeded: qattah.kind == .target ? viewModel.leftToTarget : nil) { amount in
                    try await QattahPaymentService(session: viewModel.session).pay(amount, into: qattah.id, method: .cash)
                }
            } else {
            SimulatedPaySheet(
                title: kind == .contribution ? "Contribute" : "Record payment",
                paidTo: "\(viewModel.hostName == "yourself" ? "You" : viewModel.hostName) · \(qattah.title)",
                amount: kind == .share ? viewModel.myAmountDue : kind == .choice ? viewModel.myChoiceCost.due : nil,
                amountNote: qattah.kind == .target && viewModel.leftToTarget > .zero
                    ? "\(viewModel.leftToTarget.formatted()) still needed. Give any amount you like."
                    : "Give any amount you like.",
                stillNeeded: qattah.kind == .target ? viewModel.leftToTarget : nil,
                hostFirstName: viewModel.isHost ? nil : viewModel.hostName.split(separator: " ").first.map(String.init)
            ) { amount, method, reference, screenshot in
                // A receipt: what I had is saved with the payment, and the host confirms it.
                // (The host's own items are confirmed with "Chosen", not paid.)
                if kind == .choice {
                    return try await viewModel.recordPayment(amount, method: method, for: viewModel.myChoice,
                                                             reference: reference, screenshot: screenshot)
                }
                // A member's payment waits for the host to confirm it. The host has nobody to
                // confirm for them, so what the host gives into their own collection counts at once.
                if !viewModel.isHost {
                    return try await viewModel.recordPayment(amount, method: method, reference: reference, screenshot: screenshot)
                }
                return try await QattahPaymentService(session: viewModel.session)
                    .pay(amount, into: qattah.id, method: method, reference: reference, screenshotBase64: screenshot)
            }
            }
        }
        .sheet(item: $checking) { payment in
            QattahPaymentCheckView(viewModel: viewModel, payment: payment, onDone: { checking = nil },
                                   onReport: { checking = nil; report(payment) })
        }
        .sheet(item: $reportingPayment) { payment in
            ReportProblemView(groupId: qattah.id, groupName: qattah.title, module: .qattah,
                              memberIds: [qattah.hostId] + qattah.participantIds.filter { $0 != qattah.hostId },
                              qattahPayment: payment, qattahHostId: qattah.hostId,
                              reason: ReportReason.forQattahPayment(payment.status, byHost: viewModel.isHost).first ?? "",
                              details: "\(payment.amount.formatted()) · \(payment.method.title) · sent \(payment.sentAt.formatted(.dateTime.day().month(.abbreviated)))")
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private func shareText(_ code: String) -> String {
        "Join my Qattah \"\(qattah.title)\" on Benah: download the app, open the Qattah tab, tap + then Join with a code, and enter \(code)"
    }

    // MARK: Close / end wording

    private var closeTitle: String {
        isSplit ? "Close this Qattah?" : "End the collection?"
    }

    private var closeMessage: String {
        let after = "Members won't be able to pay or contribute any more. You can't undo this."
        if isPicking, !qattah.itemsLeft.isEmpty {
            return "\(qattah.amountLeft.formatted()) of the receipt isn't chosen yet. If you close now, you cover it. \(after)"
        }
        if qattah.kind == .target, viewModel.leftToTarget > .zero {
            let goal = (qattah.target ?? .zero).formatted()
            return "\(viewModel.leftToTarget.formatted()) is still needed to reach the \(goal) target. \(after)"
        }
        if qattah.kind == .target {
            return "The target is reached. \(after)"
        }
        return after
    }

    // MARK: Top of the page

    private var hero: some View {
        let isLinked = qattah.linkedLammahId != nil
        return QattahHero(icon: isLinked ? .link : qattah.kind.icon, title: qattah.title,
                          subtitle: "\(viewModel.isHost ? "You organise" : "From \(viewModel.hostName)") · \(qattah.kind.title)",
                          color: isLinked ? Color.benah.lammah : Color.benah.qattah,
                          tint: isLinked ? Color.benah.lammahTint : Color.benah.qattahTint)
    }

    /// Someone who paid: the host asks to close it.
    private var closeRequestCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(viewModel.hostName) wants to close this")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            note("It closes once everyone who paid agrees. After that nobody can pay any more.")
            HStack(spacing: Space.s8) {
                Button("Keep it open") { answerClose(false) }
                    .buttonStyle(.benah(.secondary))
                Button("Agree") { answerClose(true) }
                    .buttonStyle(.benah(.primary))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
    }

    private func answerClose(_ agrees: Bool) {
        Task {
            if let text = await viewModel.answerClose(agrees) { toasts.show(text) }
        }
    }

    /// Host: payments members recorded, waiting for the host to say if the money arrived.
    private var paymentsToCheckCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            QattahCardTitle(title: "Payments to check", count: viewModel.paymentsToCheck.count)
            ForEach(viewModel.paymentsToCheck) { payment in
                Button { checking = payment } label: {
                    HStack(spacing: Space.s12) {
                        PaymentMethodIcon(method: payment.method)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.name(for: payment.payerId))
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("\(payment.amount.formatted()) · \(payment.method.title)")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        StatusBadge("To check", tone: .warning)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the payment to confirm it")
            }
            note("A payment only counts once you confirm you received it.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard()
    }

    /// Member: my payment is waiting for the host, or the host said it didn't arrive.
    /// Looks like a Jam'iya debt: who I owe, the amount, and a small sheet when I tap it.
    private var myPaymentCard: some View {
        let payment = viewModel.myWaitingPayment ?? viewModel.myRefusedPayment
        return Group {
            if let payment {
                let refused = viewModel.myWaitingPayment == nil
                Button { showMyPayment = true } label: {
                    VStack(alignment: .leading, spacing: Space.s12) {
                        Text(refused ? "\(viewModel.hostName) didn't receive it"
                                     : "Waiting for \(viewModel.hostName) to confirm")
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: viewModel.hostName.initials)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                                    Text(viewModel.hostName).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    Text(payment.amount.formatted()).lineLimit(1).fixedSize()
                                }
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                                Text("\(qattah.title) · \(refused ? "not received" : "sent")")
                                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                            }
                            RowArrow()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens your payment")
                .benahCard()
                .sheet(isPresented: $showMyPayment) {
                    QattahMyPaymentSheet(payment: payment, hostName: viewModel.hostName,
                                         qattahTitle: qattah.title, refused: refused,
                                         items: qattah.pickedLines(of: viewModel.uid),
                                         itemsTitle: qattah.hasSeveralPayments(of: viewModel.uid)
                                             ? "Everything you've chosen" : "What you had",
                                         recordAgain: {
                                             showMyPayment = false
                                             // The pay sheet opens once this one has closed.
                                             Task {
                                                 try? await Task.sleep(for: .milliseconds(450))
                                                 // A collection has no fixed share: they type the amount again.
                                                 paying = qattah.isPicking ? .choice : qattah.isCollection ? .contribution : .share
                                             }
                                         },
                                         onReport: { showMyPayment = false; report(payment) })
                }
            }
        }
    }

    /// Opens Report a problem for this payment once the payment sheet has closed.
    private func report(_ payment: QattahPayment) {
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            reportingPayment = payment
        }
    }

    /// "BHD 5.000 · Cash · 30 Dec"
    private func receiptLine(_ receipt: PaymentRecord) -> String {
        "\(receipt.amount.formatted()) · \(receipt.method.title) · \(receipt.createdAt.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// Opens the report once the payment has closed.
    private func reportSoon(_ receipt: PaymentRecord) {
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            reportingReceipt = receipt
        }
    }

    /// How much is in. Who paid is in the participants list.
    private var summaryCard: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
            Text(qattah.collected.formatted())
                .benahFont(.amountL)
                .foregroundStyle(Color.benah.textPrimary)
            Text(summaryNote)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity) // centred, like the title above it
        .benahCard(padding: Space.s12)
        .accessibilityElement(children: .combine)
    }

    private var summaryNote: String {
        switch qattah.kind {
        case .equal, .custom, .itemised: "/ \(qattah.total.plainText) paid"
        case .target: "/ \((qattah.target ?? .zero).plainText) collected"
        case .flexible: "collected"
        }
    }

    // MARK: Buttons at the bottom

    /// Something to do here: the host while it's open, a member who can still pay or give.
    private var hasActions: Bool {
        guard viewModel.isOpen else { return false }
        if viewModel.isHost || !isSplit { return true }
        return isPicking ? viewModel.myChoiceCost.due > .zero || qattah.shares[viewModel.uid] == nil
                         : viewModel.myAmountDue > .zero
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: Space.s8) {
            if isPicking {
                choiceButton
            } else if !isSplit {
                Button((qattah.paid[viewModel.uid] ?? .zero) > .zero ? "Give another amount" : "Contribute") {
                    paying = .contribution
                }
                .buttonStyle(.benah(.primary))
            } else if !viewModel.isHost {
                Button("Record payment") { paying = .share }
                    .buttonStyle(.benah(.primary))
            }
            if viewModel.isHost { hostButtons }
        }
    }

    /// A receipt: what my choice costs, then members pay and the host only confirms.
    @ViewBuilder
    private var choiceButton: some View {
        let cost = viewModel.myChoiceCost
        // Only when the button doesn't say it: the host's "Chosen", or adding to what I already paid.
        if viewModel.isHost || (cost.due > .zero && cost.share != cost.due) {
            QattahValueRow(label: "Your items", value: cost.share.formatted(), isMain: true)
        }
        if viewModel.isHost {
            Button("Confirm your items") { confirmingItems = true }
            .buttonStyle(.benah(.primary))
            .disabled(!viewModel.hasNewChoice)
        } else {
            // Items already confirmed (a payment the host didn't receive): straight to recording the payment.
            let nothingNew = !viewModel.hasNewChoice && !(qattah.picks[viewModel.uid] ?? [:]).isEmpty
            // Says why the button is off.
            if let problem = viewModel.payAgainProblem {
                QattahFieldError(text: problem)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(nothingNew ? "Record payment" : "Confirm your items") {
                if nothingNew { paying = .choice } else { confirmingItems = true }
            }
            .buttonStyle(.benah(.primary))
            .disabled(!(cost.due > .zero) || viewModel.payAgainProblem != nil)
        }
    }

    @ViewBuilder
    private var hostButtons: some View {
        if qattah.closeRequestedAt != nil, !qattah.stillToAgree.isEmpty {
            note("Waiting for \(viewModel.stillToAgreeNames) to agree. Then it closes by itself.")
        }
        Group {
            if qattah.stillToAgree.isEmpty {
                Button(isSplit ? "Close Qattah" : "End collection") { confirmClose = true }
                    .buttonStyle(.benah(.destructive))
            } else {
                // Someone paid: it only closes when they agree.
                Button(qattah.closeRequestedAt == nil ? "Ask to close" : "Ask again") { confirmAsk = true }
                    .buttonStyle(.benah(.destructive))
                    .disabled(qattah.nextCloseRequest() != nil)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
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
                if viewModel.undoMarkPaid() {
                    toasts.show("Undone", tone: .info)
                } else {
                    toasts.show("It's already saved, so it can't be undone.", tone: .info)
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
    }

    // MARK: People

    /// Collections are voluntary, so only the host sees who gave something (change note 3).
    private var seesWhoGave: Bool { isSplit || viewModel.isHost }

    /// Splits: who still has to pay comes first (the host keeps the top), then the rest
    /// in their original order.
    private var orderedPeople: [String] {
        guard isSplit else { return qattah.currentIds }
        let unpaid = qattah.participantIds.filter { $0 != qattah.hostId && !qattah.hasPaid($0) }
        let rest = qattah.participantIds.filter { !unpaid.contains($0) && $0 != qattah.hostId }
        return [qattah.hostId] + unpaid + rest
    }

    private var peopleCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            QattahCardTitle(title: "Participants", count: qattah.currentIds.count)
            let canSwipe = orderedPeople.contains(where: hasMenu)
            ForEach(orderedPeople, id: \.self) { id in
                rowWithActions(id)
                // After the last person only when a note follows.
                if isPicking || canSwipe || id != orderedPeople.last { Divider() }
            }
            if isPicking { note("Everyone chooses what they had and pays straight away.") }
            if canSwipe { note("Swipe left on a person for more actions.") }
            if viewModel.isHost, qattah.givenByLeft > .zero {
                note("The total includes \(qattah.hidesGivenByLeft ? "money" : qattah.givenByLeft.formatted()) from people who left.")
            }
        }
        .benahCard()
        .sheet(item: $openPaid) { person in
            QattahPaidPersonView(viewModel: viewModel, personId: person.id, onDone: { openPaid = nil },
                                 onReport: { openPaid = nil; reportSoon($0) })
        }
        .sheet(item: $reportingReceipt) { receipt in
            ReportProblemView(groupId: qattah.id, groupName: qattah.title, module: .qattah,
                              memberIds: [qattah.hostId] + qattah.participantIds.filter { $0 != qattah.hostId },
                              qattahReceipt: receipt, qattahHostId: qattah.hostId,
                              reason: ReportReason.markedByMistake,
                              details: "\(viewModel.name(for: receipt.payerId)) · \(receiptLine(receipt))")
        }
    }

    // MARK: One person's actions (host)

    private func canRemind(_ id: String) -> Bool {
        viewModel.isHost && viewModel.isOpen && viewModel.unpaidIds.contains(id)
    }
    private func hasMenu(_ id: String) -> Bool { canRemind(id) || viewModel.canRemove(id) }

    /// Slides left to show what the host can do for this person.
    private func rowWithActions(_ id: String) -> some View {
        SwipeButtonsRow(id: id, actions: actions(for: id), openId: $swiped) { tappableRow(id) }
    }

    private func actions(for id: String) -> [SwipeButton] {
        let name = viewModel.name(for: id)
        var list: [SwipeButton] = []
        if canRemind(id) {
            let isReady = viewModel.nextReminder(for: id) == nil
            list.append(SwipeButton(.remind, title: isReady ? nil : "Reminded", symbol: isReady ? nil : "checkmark",
                                    spoken: isReady ? "Remind \(name)" : "\(name) was reminded less than an hour ago",
                                    isOn: isReady) { remind(id) })
            // On a receipt people pay for their own items.
            if !isPicking { list.append(SwipeButton(.paidCash, spoken: "Mark \(name) as paid in cash") { markPaid(id) }) }
        }
        if viewModel.canRemove(id) {
            list.append(SwipeButton(.remove, spoken: "Remove \(name)") { removing = id })
        }
        return list
    }

    /// Host: a paid person opens their payment, with an arrow like in Jam'iya (31 Dec, Sarah).
    @ViewBuilder
    private func tappableRow(_ id: String) -> some View {
        let opens = viewModel.canReportPaid(id)
        // One arrow anywhere: every row keeps the space, so all the badges line up.
        if opens || orderedPeople.contains(where: { viewModel.canReportPaid($0) }) {
            let row = HStack(spacing: Space.s12) {
                personRow(id)
                RowArrow().opacity(opens ? 1 : 0)
            }
            .contentShape(Rectangle())
            if opens {
                Button { openPaid = PaidPerson(id: id) } label: { row }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the payment")
            } else {
                row
            }
        } else {
            personRow(id)
        }
    }

    private func remind(_ id: String) {
        Task { if let text = await viewModel.remind(id) { toasts.show(text) } }
    }

    private func markPaid(_ id: String) {
        Task { await viewModel.markPaid(id) }
    }

    // MARK: Receipt items (R3)

    /// The receipt's lines, with how much of each I had (while it's open) and what's left.
    private var itemsCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            QattahCardTitle(title: isPicking && viewModel.isOpen ? "Choose what you had" : "Receipt",
                            count: qattah.items.count)
            if isPicking && viewModel.isOpen {
                note("Choose how many you had. Shared one? Tap Share and pick your part.")
            }
            ForEach(qattah.items) { item in
                VStack(alignment: .leading, spacing: Space.s8) {
                    HStack(spacing: Space.s12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textPrimary)
                            if item.quantity > 1 {
                                Text("\(item.quantity) × \(item.unitPrice.formatted())")
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                            if let left = qattah.leftText(of: item) {
                                Text(left)
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                        Spacer()
                        Text(item.lineTotal.formatted())
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                    if isPicking && viewModel.isOpen && viewModel.range(of: item).upperBound > 0 {
                        HowManyRow(viewModel: viewModel, item: item)
                    }
                }
                Divider()
            }
            if qattah.extras > .zero {
                QattahValueRow(label: qattah.includedVat > .zero ? "Service" : "VAT and service", value: qattah.extras.formatted())
            }
            if qattah.includedVat > .zero {
                QattahValueRow(label: "VAT (already in the prices)", value: qattah.includedVat.formatted())
            }
            if qattah.discount > .zero {
                QattahValueRow(label: "Discount", value: "- \(qattah.discount.formatted())")
            }
            QattahValueRow(label: "Total", value: qattah.total.formatted(), isMain: true)
        }
        .benahCard()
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
                    Text(qattah.shares[id].map { "Had \($0.formatted())" } ?? "Hasn't chosen yet")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if isSplit {
                    Text("Share \((qattah.shares[id] ?? .zero).formatted())")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if qattah.invitedIds.contains(id) {
                    Text("Hasn't answered yet")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if qattah.showsAmount(of: id, to: viewModel.uid) { // my own amount, always
                    Text("Gave \(paid.formatted())" + (id == viewModel.uid && viewModel.hidesMyAmount ? " · hidden from others" : ""))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if viewModel.isHost {
                    Text("Amount hidden")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer()
            if qattah.invitedIds.contains(id) {
                StatusBadge("Invited", tone: .info)
            } else if isPicking {
                let hasChosen = qattah.shares[id] != nil
                if id == qattah.hostId {
                    StatusBadge(hasChosen ? "Chosen" : "Not yet", tone: hasChosen ? .success : .neutral)
                } else if qattah.waitingPayment(of: id) != nil {
                    waitingBadge
                } else if qattah.hasPaid(id) {
                    StatusBadge("Paid", tone: .success)
                } else if hasChosen {
                    // Chose items but the payment isn't confirmed (not sent yet, or not received).
                    StatusBadge("Unpaid", tone: .warning)
                } else {
                    StatusBadge("Not yet", tone: .neutral)
                }
            } else if isSplit {
                if qattah.hasPaid(id) {
                    StatusBadge("Paid", tone: .success)
                } else if qattah.waitingPayment(of: id) != nil {
                    waitingBadge
                } else {
                    StatusBadge("Unpaid", tone: .warning)
                }
            } else if seesWhoGave || id == viewModel.uid {
                if paid == .zero, qattah.waitingPayment(of: id) != nil {
                    waitingBadge
                } else {
                    StatusBadge(paid > .zero ? "Gave" : "Not yet",
                                tone: paid > .zero ? .success : .neutral)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A payment is waiting for the host: the host sees "To check", everyone else "Sent".
    @ViewBuilder
    private var waitingBadge: some View {
        if viewModel.isHost { StatusBadge("To check", tone: .warning) } else { StatusBadge("Sent", tone: .info) }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } })
    }
}

/// − 2 + and "Share": how many of one item I had.
private struct HowManyRow: View {
    let viewModel: QattahDetailViewModel
    let item: ReceiptItem

    var body: some View {
        let parts = viewModel.chosenParts(of: item)
        let range = viewModel.range(of: item)
        HStack(spacing: Space.s12) {
            stepButton("minus.circle.fill", "One less \(item.name)", isOn: parts > range.lowerBound) { viewModel.step(item, by: -1) }
            Text(ReceiptItem.text(parts: parts))
                .benahFont(.bodyMStrong)
                .foregroundStyle(parts > 0 ? Color.benah.qattah : Color.benah.textTertiary)
                .frame(minWidth: 32)
                .accessibilityLabel("You had \(ReceiptItem.text(parts: parts))")
            stepButton("plus.circle.fill", "One more \(item.name)", isOn: parts < range.upperBound) { viewModel.step(item, by: 1) }
            Spacer()
            Menu("Share") {
                ForEach(2...max(2, min(10, viewModel.qattah?.currentIds.count ?? 2)), id: \.self) { people in
                    let wanted = wholePieces(parts) + ReceiptItem.partsPerPiece / people
                    Button("One between \(people) people") { viewModel.setParts(wanted, of: item) }
                        .disabled(!range.contains(wanted))
                }
            }
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.qattah)
            .accessibilityLabel("Share one \(item.name)")
        }
    }

    /// The full pieces already chosen stay; only the shared one changes.
    private func wholePieces(_ parts: Int) -> Int {
        // The last piece is the one being shared: "1" becomes "½", not "1½".
        let whole = parts / ReceiptItem.partsPerPiece
        let isWhole = parts % ReceiptItem.partsPerPiece == 0
        return max(0, isWhole ? whole - 1 : whole) * ReceiptItem.partsPerPiece
    }

    private func stepButton(_ icon: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(isOn ? Color.benah.qattah : Color.benah.borderStrong)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(!isOn)
        .accessibilityLabel(label)
    }
}
