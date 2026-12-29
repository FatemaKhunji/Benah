// ActiveJamiyaView.swift
// Figma: Active-Round1HostUnpaid, Active-AfterYourPayment, ReminderSentToAhmedSalehAndAliMansoor,
//        ReminderSentToZainabIsa (all _FatimaAhmed_202407451)
// Task: J7 · Active round & reminders
//
// The running Jam'iya: who receives this round, who has paid, record my payment, answer
// the payments sent to me, cover a late member, and what is still owed.
// Rounds move on by date (JamiyaService.moveOnIfDue).

import SwiftUI

struct ActiveJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var swaps: [SwapRequest] = []
    @State private var sheet: JamiyaPaymentSheet?
    @State private var openDebt: JamiyaDebt?
    /// The list of all my debts here, from a notification.
    @State private var showMoneyOwed = false
    @State private var showEarlierRounds = false
    /// The only earlier round that needs me.
    @State private var openRound: Int?
    @State private var busy = false
    @State private var showSchedule = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { jamiya.isHost(myId) }
    private var round: Int { jamiya.currentRound }
    private var recipient: String? { jamiya.recipient(ofRound: round) }
    private var shares: [JamiyaShare] { jamiya.ledger().shares(inRound: round).unpaidFirst }
    private var myShare: JamiyaShare? { myId.flatMap { jamiya.currentShare(of: $0) } }
    private var iNeedToPay: Bool { myId.map { jamiya.needsToPay($0) } ?? false }
    private var amount: String { jamiya.monthlyContribution.formatted() }
    private var recipientName: String { recipient.map { names.firstName($0) } ?? "the member" }
    private func shortDay(_ date: Date) -> String {
        date.benahShortDay
    }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaPageCard(jamiya: jamiya, myId: myId).jamiyaPageCard(jamiya.id)
                VStack(alignment: .leading, spacing: Space.s16) { belowCard }
                    .walletPageDetails(jamiya.id)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .navigationDestination(isPresented: $showSchedule) {
            ChooseTurnView(jamiyaId: jamiya.id)
        }
        // Opened from a swap notification: go straight to Turns & swaps.
        .onChange(of: NotificationRouter.shared.pendingTurnsJamiyaId, initial: true) { _, id in
            guard id == jamiya.id else { return }
            NotificationRouter.shared.pendingTurnsJamiyaId = nil
            showSchedule = true
        }
        .navigationDestination(item: $openRound) { JamiyaRoundView(jamiya: jamiya, round: $0, myId: myId ?? "") }
        .navigationDestination(isPresented: $showEarlierRounds) { EarlierRoundsView(jamiya: jamiya, myId: myId ?? "") }
        .navigationDestination(isPresented: $showMoneyOwed) { MoneyOwedView(jamiya: jamiya, myId: myId ?? "") }
        // Opened from a debt notification: go straight to Money owed.
        .onChange(of: NotificationRouter.shared.pendingMoneyOwedJamiyaId, initial: true) { _, id in
            guard id == jamiya.id else { return }
            NotificationRouter.shared.pendingMoneyOwedJamiyaId = nil
            showMoneyOwed = true
        }
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        .opensNotifiedPayment(in: jamiya, myId: myId, sheet: $sheet)
        .debtSheet($openDebt, in: [jamiya], myId: myId)
        .toolbar {
            JamiyaBarTitle(jamiya: jamiya, myId: myId)
            // Turns, Remind and Calendar are shortcuts under the card.
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                          showsJamiyaRules: true, memberIds: jamiya.memberIds)
            }
        }
        .task(id: jamiya.id) { await listenSwaps() }
        .followsReminders(of: jamiya.id, isOn: mayRemind)
        .task(id: "\(jamiya.id)-\(round)-\(iNeedToPay)") { await automaticReminders() }
    }

    @ViewBuilder private var belowCard: some View {
        if jamiya.hasNotStartedYet {
            NoticeCard(icon: .calendar,
                       title: "\(jamiya.startsInText) · \(jamiya.firstPayoutDate.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))",
                       message: "The first contribution and payout are on that day.", tone: .info)
        }
        shortcuts
        myNotice
        payButton
        let covers = jamiya.coverDebts(for: myId ?? "")
        CoverDebtsRow(debts: covers, myId: myId ?? "") { open(covers) }
        let earlier = jamiya.earlierRounds(for: myId ?? "")
        EarlierRoundsRow(summary: earlier) {
            if earlier.rounds.count == 1 { openRound = earlier.rounds[0] } else { showEarlierRounds = true }
        }
        checksRow
        memberSections
    }

    // MARK: - Shortcuts

    /// What can't be used now is dimmed. Remind is only for the host and whoever receives this round.
    /// Turns and swap requests live only in Turns & swaps.
    private var shortcuts: some View {
        let calendarChoices = CalendarChoice.jamiya(jamiya, round: round, iHavePaid: !iNeedToPay)
        return HStack(alignment: .top, spacing: 0) {
            Button { showSchedule = true } label: {
                JamiyaShortcutLabel(title: "Turns", systemImage: "arrow.left.arrow.right", hasDot: swaps.needsMe(myId, in: jamiya))
            }
            .accessibilityHint(swaps.needsMe(myId, in: jamiya) ? "A swap request waits for you" : "Opens Turns & swaps")
            if mayRemind { remindShortcut }
            if calendarChoices.isEmpty {
                Button {} label: { JamiyaShortcutLabel(title: "Calendar", systemImage: "calendar") }
                    .disabled(true)
                    .accessibilityHint("No dates left to add")
            } else {
                AddToCalendarButton(choices: calendarChoices, isShortcut: true)
            }
        }
        .buttonStyle(JamiyaShortcutStyle())
        .padding(.vertical, Space.s4)
    }

    /// Reminds everyone who hasn't paid. Each member once an hour at most, whoever sends it.
    private var remindShortcut: some View {
        let others = shares.filter(canRemind)
        let ready = others.filter { nextReminder($0) == nil }
        return Button {
            // Nobody ready: says when the next reminder can go out.
            Task { await remind(ready.isEmpty ? others : ready) }
        } label: {
            JamiyaShortcutLabel(title: "Remind", systemImage: "bell", isDimmed: ready.isEmpty)
        }
        .disabled(busy || others.isEmpty)
        .needsConnection()
        .accessibilityLabel(others.isEmpty ? "Remind" : "Remind \(others.count) unpaid member\(others.count == 1 ? "" : "s")")
        .accessibilityHint(!isHost && !JamiyaRemindLimit.shared.isShared(jamiya.id) ? "Not available yet"
                           : others.isEmpty ? "Nobody to remind now" : ready.isEmpty ? "Already reminded, try again later" : "")
    }

    /// Always there. Dimmed, saying why, while I have nothing to record this round; what I owe
    /// from earlier rounds has its own rows below.
    private var payButton: some View {
        let repay = myShare?.isDebt == true
        let record = "Record payment to \(myShare.map { names.firstName($0.creditorId) } ?? "the member")"
        return VStack(spacing: Space.s4) {
            Button(iNeedToPay ? record : nothingToRecord ?? record) {
                if let myShare { sheet = .record(myShare) }
            }
            .buttonStyle(.benah(.primary))
            .disabled(!iNeedToPay)
            .needsConnection()
            .accessibilityHint(iNeedToPay ? "" : "Nothing to record this round")
            if iNeedToPay, !repay, jamiya.isLate(myId ?? "") == false {
                Text("Pay outside Benah first.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    /// Why there is nothing to record. Nil when the notice above already says it.
    private var nothingToRecord: String? {
        guard let share = myShare else { return "Your turn to receive" }
        if let person = share.coveredBy { return "Covered by \(names.firstName(person))" }
        switch share.state {
        case .waiting(let payment) where payment.payerId != myId: return "Covered by \(names.firstName(payment.payerId))"
        case .waiting, .paid: return share.isDebt ? "Repayment recorded" : "Payment recorded"
        case .forgiven: return "Forgiven by \(names.firstName(share.creditorId))"
        default: return nil
        }
    }

    /// What this round means for me, only when it needs saying: not received, late, or cancelled out.
    @ViewBuilder private var myNotice: some View {
        if let share = myShare {
            let refusedBy = share.coveredBy == nil ? share.rejected.map { names.firstName($0.receiverId) } : nil
            switch share.state {
            case .late(let daysLeft):
                let payBy = shortDay(jamiya.graceEnd(ofRound: round))
                if let refusedBy {
                    NoticeCard(icon: .alert, title: "\(refusedBy) didn't receive your payment",
                               message: "Check it with them, then record it again by \(payBy) (\(daysText(daysLeft)) left). After that, you'll owe \(recipientName) \(amount).",
                               tone: .danger)
                } else {
                    NoticeCard(icon: .clock, title: "Your payment is late, \(daysText(daysLeft)) left",
                               message: "Pay by \(payBy). After that, you'll owe \(recipientName) \(amount).",
                               tone: .danger)
                }
            case .cancelled(let other):
                NoticeCard(icon: .check, title: "You don't need to pay this round",
                           message: "\(names.firstName(share.creditorId)) owed you \(amount) from round \(other). The two payments cancel, so you're both settled.",
                           tone: .success)
            default:
                if let refusedBy {
                    NoticeCard(icon: .alert, title: "\(refusedBy) didn't receive your payment",
                               message: "Check it with them, then record it again.", tone: .danger)
                }
            }
        }
    }

    private func daysText(_ days: Int) -> String { "\(days) day\(days == 1 ? "" : "s")" }

    /// Payments of this round to check that no other row shows. Each payment is on the page once.
    private var otherChecks: [JamiyaPayment] {
        (myId.map { jamiya.paymentsToAnswer(by: $0, notIn: shares) } ?? []).filter { $0.round == round }
    }

    private var mayRemind: Bool { isHost || jamiya.isReceiving(myId ?? "") }

    /// Members who still have to pay. The receiver reminds only once the server keeps the times
    /// they share with the host; until then their button is dimmed.
    private func canRemind(_ share: JamiyaShare) -> Bool {
        (isHost || mayRemind && JamiyaRemindLimit.shared.isShared(jamiya.id)) && share.memberId != myId && share.needsPayment && share.coveredBy == nil
    }

    /// Members with a problem are listed first. More than three push the payments waiting for my answer
    /// off the screen: then this says so above them.
    @ViewBuilder private var checksRow: some View {
        let checks = (myId.map { jamiya.paymentsToAnswer(by: $0) } ?? []).filter { $0.round == round && $0.kind != .repayment }
        if let first = checks.first, shares.filter({ MemberPaymentMark($0).section == .problem }).count > 3 {
            QuietRow(title: checks.count == 1 ? "\(names.firstName(first.payerId)) sent a payment" : "\(checks.count) payments sent",
                     status: "To check", color: Color.benah.warning) { sheet = .payment(first) }
        }
    }

    // MARK: - Members this round

    /// Red, yellow and green cards: who has a problem, who hasn't paid yet, who has. Each only when
    /// somebody is in it.
    @ViewBuilder private var memberSections: some View {
        let rows = shares.map { share in
            (share: share, mark: MemberPaymentMark(share, toCheck: share.waitingPayment.map { jamiya.canAnswer($0, by: myId ?? "") } ?? false))
        }
        ForEach(MemberPaymentMark.Section.allCases, id: \.self) { section in
            let items = rows.filter { $0.mark.section == section }
            // Payments that wait for my answer come first, then unpaid, then sent.
            let mine = items.filter { $0.mark.note == MemberPaymentMark.check.note }
            let others = items.filter { $0.mark.note != MemberPaymentMark.check.note }
            let checks = section == .pending ? otherChecks : []
            if !items.isEmpty || !checks.isEmpty {
                VStack(spacing: Space.s16) {
                    ForEach(checks) { payment in
                        let name = names.name(payment.payerId)
                        Button { sheet = .payment(payment) } label: {
                            MemberPaymentRow(name: name, avatarName: name, mark: .check, spoken: "To check")
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the payment")
                    }
                    ForEach(mine + others, id: \.share.id) { memberRow($0.share, $0.mark) }
                }
                .benahCard()
            }
        }
    }

    /// Tap: the payment, my debt, or covering theirs. Press and hold, for the host and the receiver: Remind.
    @ViewBuilder private func memberRow(_ share: JamiyaShare, _ mark: MemberPaymentMark) -> some View {
        let line = ShareLine(share, in: jamiya, me: myId, isPast: false, name: names.name)
        let action = jamiya.action(for: share, by: myId)
        let row = MemberPaymentRow(name: names.you(share.memberId, me: myId), avatarName: names.name(share.memberId),
                                   mark: mark, spoken: "\(line.spoken ?? line.badge), \(line.detail)")
        if action == nil && !canRemind(share) {
            row
        } else {
            Button { open(action, share) } label: { row }
                .buttonStyle(.plain)
                .contextMenu {
                    if canRemind(share) {
                        Button { Task { await remind([share]) } } label: { Label("Remind", systemImage: "bell") }
                    }
                }
        }
    }

    /// The repayment to check, my only such debt, or the list of all my debts here.
    private func open(_ covers: CoverDebts) {
        if case .toCheck(let payment) = covers.status {
            sheet = .payment(payment)
        } else if let share = covers.onlyDebt {
            openDebt = JamiyaDebt(share, in: jamiya)
        } else {
            showMoneyOwed = true
        }
    }

    /// What a row opens: the payment waiting for an answer, my own debt, or covering theirs.
    private func open(_ action: JamiyaShare.Action?, _ share: JamiyaShare) {
        switch action {
        case .payment(let payment): sheet = .payment(payment)
        case .debt, .cover, .receive: openDebt = JamiyaDebt(share, in: jamiya)
        case nil: break
        }
    }

    // MARK: - Actions

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiya.id) { swaps = items }
        } catch {}
    }

    /// Automatic notices in the bell. (Reminders on the phone itself: JamiyaReminders.)
    private func automaticReminders() async {
        guard let service else { return }
        await service.sendAutomaticNotices(jamiya.id)
    }

    private func nextReminder(_ share: JamiyaShare) -> Date? {
        JamiyaRemindLimit.shared.next(share.memberId, in: jamiya.id, by: myId)
    }

    private func remind(_ shares: [JamiyaShare]) async {
        guard let service, !busy else { return }
        if let next = shares.compactMap(nextReminder).min(), shares.allSatisfy({ nextReminder($0) != nil }) {
            toasts.show(JamiyaRemindLimit.note(next), tone: .info, reduceMotion: reduceMotion)
            return
        }
        busy = true
        defer { busy = false }
        let result = await service.remindToPay(shares, in: jamiya)
        if let problem = JamiyaRemindLimit.problem(result) {
            toasts.show(problem, tone: result.tooSoon ? .info : .danger, reduceMotion: reduceMotion)
        } else {
            toasts.show("Reminder sent to \(names.list(result.reminded))", tone: .success, reduceMotion: reduceMotion)
        }
    }
}
