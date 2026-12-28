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
    private var recipientShort: String { recipient.map { names.shortName($0, among: jamiya.memberIds) } ?? "the member" }
    private var recipientDisplay: String { recipient.map { names.display($0, me: myId) } ?? "–" }
    private func shortDay(_ date: Date) -> String {
        date.benahShortDay
    }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaTitle(title: jamiya.name,
                            spokenState: jamiya.hasNotStartedYet ? jamiya.startsInText : "Active")
                if jamiya.hasNotStartedYet {
                    NoticeCard(icon: .calendar,
                               title: "\(jamiya.startsInText) · \(jamiya.firstPayoutDate.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))",
                               message: "The first contribution and payout are on that day.", tone: .info)
                }
                Button { showSchedule = true } label: { roundCard }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Turns & swaps")
                myNotice
                if iNeedToPay { payButton }
                let covers = jamiya.coverDebts(for: myId ?? "")
                CoverDebtsRow(debts: covers, myId: myId ?? "") { open(covers) }
                let earlier = jamiya.earlierRounds(for: myId ?? "")
                EarlierRoundsRow(summary: earlier) {
                    if earlier.rounds.count == 1 { openRound = earlier.rounds[0] } else { showEarlierRounds = true }
                }
                paymentsCard
                // Turns and swap requests live only in Turns & swaps (the blue card, or ⋯).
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
            let calendarChoices = CalendarChoice.jamiya(jamiya, round: round, iHavePaid: !iNeedToPay)
            if !calendarChoices.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    AddToCalendarButton(choices: calendarChoices)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                          onSchedule: { showSchedule = true }, showsJamiyaRules: true,
                          memberIds: jamiya.memberIds)
            }
        }
        .task(id: jamiya.id) { await listenSwaps() }
        .task(id: "\(jamiya.id)-\(round)-\(iNeedToPay)") { await automaticReminders() }
    }

    // MARK: - Round summary (navy card)

    /// Bright blue in light mode, navy in dark mode (easier on the eyes at night).
    private var roundCardColor: Color { Color(lightHex: 0x0973DE, darkHex: 0x263D60) }

    /// One compact card: whose payout it is, how much, when, and how many have paid.
    private var roundCard: some View {
        let (done, total) = jamiya.roundProgress
        return VStack(spacing: Space.s12) {
            // Top: which round · when
            HStack {
                HStack(spacing: Space.s4) {
                    Text("Round \(round) of \(jamiya.memberCount)")
                    BenahIconView(.chevron, size: 11).accessibilityHidden(true)
                }
                Spacer()
                Text(shortDay(jamiya.date(ofRound: round)))
            }
            .benahFont(.captionStrong)
            .foregroundStyle(Color.benah.textOnBrandMuted)

            // Middle: who gets how much
            VStack(spacing: 2) {
                Text(jamiya.payout.formatted())
                    .benahFont(.amountXL)
                    .foregroundStyle(Color.benah.textOnBrand)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("to \(recipientDisplay)")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textOnBrandMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)

            // Bottom: progress · paid on the left, still to come on the right
            VStack(spacing: Space.s4) {
                ProgressView(value: Double(done) / Double(max(total, 1)))
                    .tint(Color.benah.brandSaffron)
                    .accessibilityHidden(true)
                HStack {
                    Text("\(done) of \(total) \(jamiya.roundWord())")
                    Spacer()
                    if done < total { Text("\((jamiya.monthlyContribution * (total - done)).formatted()) to come") }
                }
                .benahFont(.captionStrong)
                .foregroundStyle(Color.benah.textOnBrand)
            }
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(roundCardColor, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Only while I still have to pay this round; my status is also in the Payments list.
    private var payButton: some View {
        let repay = myShare?.isDebt == true
        return VStack(spacing: Space.s4) {
            Button(repay ? "Record my repayment" : myShare?.rejected != nil ? "Record it again" : "Record payment to \(recipientShort)") {
                if let myShare { sheet = .record(myShare) }
            }
            .buttonStyle(.benah(.primary))
            .needsConnection()
            if !repay, jamiya.isLate(myId ?? "") == false {
                Text("Pay outside Benah first.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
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

    /// Host only, for members who still have to pay: Remind.
    private func paymentActions(for share: JamiyaShare) -> [SwipeAction] {
        guard isHost, share.memberId != myId, share.needsPayment, share.coveredBy == nil else { return [] }
        return [SwipeAction(title: "Remind", icon: .bell, tint: Color.benah.warning) {
            Task { await remind([share]) }
        }]
    }

    // MARK: - Payments this round

    private var paymentsCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Payments this round").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            let opens = !otherChecks.isEmpty || shares.contains { jamiya.action(for: $0, by: myId) != nil }
            ForEach(shares) { share in
                let swipes = paymentActions(for: share)
                let action = jamiya.action(for: share, by: myId)
                SwipeActionsRow(actions: swipes, onTap: action == nil ? nil : { open(action, share) }) {
                    ShareRow(jamiya: jamiya, share: share, myId: myId, action: action, keepsArrowSpace: opens,
                             swipes: !swipes.isEmpty) { open(action, share) }
                }
            }
            ForEach(otherChecks) { payment in
                PaymentToCheckRow(jamiya: jamiya, payment: payment, myId: myId) { sheet = .payment(payment) }
            }
            let others = shares.filter { !paymentActions(for: $0).isEmpty }
            if !others.isEmpty {
                // Each member once an hour at most, so nobody is flooded.
                let ready = others.filter { nextReminder($0) == nil }
                let count = ready.isEmpty ? others.count : ready.count
                if ready.isEmpty, let next = others.compactMap(nextReminder).min() {
                    Text(JamiyaRemindLimit.note(next))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Button("Remind \(count) unpaid member\(count == 1 ? "" : "s")") {
                    Task { await remind(ready) }
                }
                .buttonStyle(.benah(.secondary))
                .disabled(busy || ready.isEmpty)
                .needsConnection()
            }
        }
        .benahCard()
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
        let reminded = await service.remindToPay(shares, in: jamiya)
        if reminded.isEmpty {
            toasts.show("Couldn't send the reminder. Check your connection and try again.", tone: .danger, reduceMotion: reduceMotion)
        } else {
            toasts.show("Reminder sent to \(names.list(reminded))", tone: .success, reduceMotion: reduceMotion)
        }
    }
}
