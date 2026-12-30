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
    /// The member whose row is slid open.
    @State private var swiped: String?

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
            // A tap anywhere closes the open row, and still does what it does there.
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { closeSwiped() })
        }
        .onScrollPhaseChange { _, phase in if phase == .interacting { closeSwiped() } }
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
            ToolbarItem(placement: .topBarTrailing) {
                JamiyaTurnsButton(hasSwap: swaps.needsMe(myId, in: jamiya), hint: "Opens Turns & swaps") { showSchedule = true }
            }
            // Two round buttons, not one wide one.
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                          calendar: CalendarChoice.jamiya(jamiya, round: round, iHavePaid: !iNeedToPay),
                          onRemindAll: mayRemind ? { Task { await remind(toRemind) } } : nil,
                          canRemindAll: !toRemind.isEmpty && !busy && Connectivity.shared.isOnline,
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
    /// they share with the host.
    private func canRemind(_ share: JamiyaShare) -> Bool {
        (isHost || mayRemind && JamiyaRemindLimit.shared.isShared(jamiya.id)) && share.memberId != myId && share.needsPayment && share.coveredBy == nil
    }

    /// Who can be reminded now. Each member once an hour at most, whoever sends it.
    private var toRemind: [JamiyaShare] { shares.filter { canRemind($0) && nextReminder($0) == nil } }

    private func closeSwiped() {
        if swiped != nil { withAnimation(.snappy) { swiped = nil } }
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
        // One arrow anywhere: every row keeps the space, so all the marks line up.
        let opens = !otherChecks.isEmpty || shares.contains { jamiya.action(for: $0, by: myId) != nil }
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
                        MemberPaymentRow(name: name, avatarName: name, mark: .check, spoken: "To check",
                                         hint: "Opens the payment") { sheet = .payment(payment) }
                    }
                    ForEach(mine + others, id: \.share.id) { memberRow($0.share, $0.mark, opens: opens) }
                }
                .benahCard()
            }
        }
    }

    /// Tap: the payment, my debt, or covering theirs. Slide left or press and hold, for the host and the receiver: Remind.
    @ViewBuilder private func memberRow(_ share: JamiyaShare, _ mark: MemberPaymentMark, opens: Bool) -> some View {
        let line = ShareLine(share, in: jamiya, me: myId, isPast: false, name: names.name)
        let action = jamiya.action(for: share, by: myId)
        let row = MemberPaymentRow(name: names.you(share.memberId, me: myId), avatarName: names.name(share.memberId),
                                   mark: mark, spoken: "\(line.spoken ?? line.badge), \(line.detail)",
                                   keepsArrowSpace: opens, hint: action?.opensHint ?? "",
                                   open: action.map { action in { open(action, share) } })
        if canRemind(share) {
            RemindSwipeRow(id: share.memberId, name: names.firstName(share.memberId), isReady: nextReminder(share) == nil && !busy,
                           openId: $swiped, remind: { Task { await remind([share]) } }) {
                row.contextMenu {
                    Button { Task { await remind([share]) } } label: { Label("Remind", systemImage: "bell") }
                }
            }
        } else {
            row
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
