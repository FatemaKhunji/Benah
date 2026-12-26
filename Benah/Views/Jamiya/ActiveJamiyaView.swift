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
    @State private var busy = false
    @State private var showSchedule = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { jamiya.isHost(myId) }
    private var round: Int { jamiya.currentRound }
    private var recipient: String? { jamiya.recipient(ofRound: round) }
    private var shares: [JamiyaShare] { jamiya.ledger().shares(inRound: round) }
    /// What I owe or am owed from earlier rounds: those rows are no longer in this round's list.
    private var earlierDebts: [JamiyaShare] {
        jamiya.ledger().openDebts.filter { $0.round < round && isMyDebt($0) }
    }
    private func isMyDebt(_ share: JamiyaShare) -> Bool {
        share.isOpenDebt && (share.memberId == myId || share.creditorId == myId)
    }
    private var myShare: JamiyaShare? { myId.flatMap { jamiya.currentShare(of: $0) } }
    private var iNeedToPay: Bool { myShare?.needsPayment == true }
    private var amount: String { jamiya.monthlyContribution.formatted() }
    private var recipientName: String { recipient.map { names.firstName($0) } ?? "the member" }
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
                            badge: jamiya.hasNotStartedYet ? jamiya.startsInText : "Active",
                            badgeTone: jamiya.hasNotStartedYet ? .info : .success)
                if jamiya.hasNotStartedYet {
                    NoticeCard(icon: .calendar,
                               title: "\(jamiya.startsInText) · \(jamiya.firstPayoutDate.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).inBahrain))",
                               message: "The first contribution and payout are on that day.", tone: .info)
                }
                roundCard
                if let myId {
                    myNotice
                    ForEach(jamiya.paymentsToAnswer(by: myId)) { checkRow($0) }
                }
                if iNeedToPay { payButton }
                paymentsCard
                // Turns and swap requests live only in ⋯ → Turns & swaps.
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
        .navigationDestination(isPresented: $showMoneyOwed) { MoneyOwedView(jamiya: jamiya, myId: myId ?? "") }
        // Opened from a debt notification: go straight to Money owed.
        .onChange(of: NotificationRouter.shared.pendingMoneyOwedJamiyaId, initial: true) { _, id in
            guard id == jamiya.id else { return }
            NotificationRouter.shared.pendingMoneyOwedJamiyaId = nil
            showMoneyOwed = true
        }
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        .debtSheet($openDebt, in: [jamiya])
        .toolbar {
            let calendarChoices = CalendarChoice.jamiya(jamiya, round: round, iHavePaid: !iNeedToPay)
            if !calendarChoices.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    AddToCalendarButton(choices: calendarChoices)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            #if DEBUG
            if isHost {
                ToolbarItem(placement: .topBarTrailing) { testMenu }
            }
            #endif
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                          onSchedule: { showSchedule = true }, showsJamiyaRules: true)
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
        // "settled" once a payment was cancelled out or forgiven rather than paid.
        let allPaid = shares.allSatisfy { share in
            switch share.state {
            case .cancelled, .forgiven: false
            default: true
            }
        }
        return VStack(spacing: Space.s12) {
            // Top: which round · when
            HStack {
                Text("Round \(round) of \(jamiya.memberCount)")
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
                    Text("\(done) of \(total) \(allPaid ? "paid" : "settled")")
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
            Button(repay ? "Record my repayment" : myShare?.rejected != nil ? "Record it again" : "Record my payment") {
                if let myShare { sheet = .record(myShare) }
            }
            .buttonStyle(.benah(.primary))
            .needsConnection()
            if !repay, jamiya.isLate(myId ?? "") == false {
                Text("Pay \(recipientName) outside Benah first. Due \(shortDay(jamiya.dueDate(ofRound: round))).")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    /// What this round means for me, only when it needs saying: not received, late, or cancelled out.
    @ViewBuilder private var myNotice: some View {
        if let share = myShare {
            if share.rejected != nil {
                NoticeCard(icon: .alert, title: "\(names.firstName(share.rejected?.receiverId ?? share.receiverId)) didn't receive your payment",
                           message: "Check it with them, then record it again.", tone: .danger)
            }
            switch share.state {
            case .late(let daysLeft):
                NoticeCard(icon: .clock, title: "Your payment is late, \(daysText(daysLeft)) left",
                           message: "Pay by \(shortDay(jamiya.graceEnd(ofRound: round))). After that, you'll owe \(recipientName) \(amount).",
                           tone: .danger)
            case .cancelled(let other):
                NoticeCard(icon: .check, title: "You don't need to pay this round",
                           message: "\(names.firstName(share.creditorId)) owed you \(amount) from round \(other). The two payments cancel, so you're both settled.",
                           tone: .success)
            default: EmptyView()
            }
        }
    }

    private func daysText(_ days: Int) -> String { "\(days) day\(days == 1 ? "" : "s")" }

    /// A payment waiting for my answer. Tap to check it.
    private func checkRow(_ payment: JamiyaPayment) -> some View {
        let whom = payment.receiverId == myId ? "you" : names.firstName(payment.receiverId)
        return Button { sheet = .payment(payment) } label: {
            HStack(spacing: Space.s12) {
                MemberRow(name: names.name(payment.payerId),
                          detail: "Paid \(whom) \(amount) · round \(payment.round)",
                          badge: "To check", badgeTone: .warning)
                BenahIconView(.chevron, size: 13).foregroundStyle(Color.benah.textTertiary)
            }
            .contentShape(Rectangle())
            .benahCard()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the payment")
    }

    /// Host only, for members who still have to pay: Remind.
    private func paymentActions(for share: JamiyaShare) -> [SwipeAction] {
        guard isHost, share.memberId != myId, share.needsPayment, share.coveredBy == nil else { return [] }
        return [SwipeAction(title: "Remind", icon: .bell, tint: Color.benah.warning) {
            Task { await remind([share.memberId]) }
        }]
    }

    private func status(_ share: JamiyaShare) -> (detail: String, badge: String, tone: BadgeTone) {
        let creditor = names.firstName(share.creditorId)
        switch share.state {
        case .paid: return (amount, "Paid", .success)
        case .forgiven: return ("Forgiven by \(creditor)", "Settled", .success)
        case .cancelled(let other): return ("Cancelled with round \(other)", "Settled", .success)
        case .waiting(let payment):
            let who = payment.receiverId == myId ? "You haven't" : "\(names.firstName(payment.receiverId)) hasn't"
            let covering = payment.kind == .cover ? "Covered by \(names.firstName(payment.payerId)). " : ""
            return ("\(covering)\(who) confirmed it yet", payment.receiverId == myId ? "To check" : "Sent",
                    payment.receiverId == myId ? .warning : .info)
        case .owed:
            let detail = share.coveredBy == nil ? amount : "Covered by \(share.coveredBy == myId ? "you" : creditor)"
            if share.creditorId == myId { return (detail, "Owes", .danger) }
            return (detail, share.memberId == myId ? "You owe \(creditor)" : "Owes \(creditor)", .danger)
        case .late(let daysLeft):
            return ("\(daysText(daysLeft)) left", share.rejected == nil ? "Late" : "Not received", .danger)
        case .unpaid:
            return share.rejected == nil ? (amount, "Unpaid", .warning) : (amount, "Not received", .danger)
        }
    }

    /// Anyone but the late member and whoever receives this round can cover it.
    private func canCover(_ share: JamiyaShare) -> Bool {
        share.canBeCovered && share.memberId != myId && share.receiverId != myId
    }

    /// The payer, the receiver and the host can open a payment that is waiting for its answer.
    private func canOpen(_ payment: JamiyaPayment) -> Bool {
        isHost || payment.payerId == myId || payment.receiverId == myId
    }

    // MARK: - Payments this round

    private var paymentsCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Payments this round").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            ForEach(shares) { share in
                let actions = paymentActions(for: share)
                VStack(alignment: .leading, spacing: Space.s4) {
                    SwipeActionsRow(actions: actions, onTap: isMyDebt(share) ? { open(share) } : nil) {
                        paymentRow(share, swipes: !actions.isEmpty)
                    }
                    if canCover(share) {
                        Button("Cover \(names.firstName(share.memberId))'s payment") { sheet = .cover(share) }
                            .buttonStyle(.benah(.secondary, size: .small, fullWidth: false))
                            .padding(.leading, 52)
                    }
                }
            }
            let others = shares.filter { !paymentActions(for: $0).isEmpty }.map(\.memberId)
            if !others.isEmpty {
                Button("Remind \(others.count) unpaid member\(others.count == 1 ? "" : "s")") {
                    Task { await remind(others) }
                }
                .buttonStyle(.benah(.secondary))
                .disabled(busy)
            }
            let earlier = earlierDebts
            if !earlier.isEmpty {
                Text("Earlier rounds").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    .padding(.top, Space.s4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(earlier) { earlierDebtRow($0) }
            }
        }
        .benahCard()
    }

    @ViewBuilder private func paymentRow(_ share: JamiyaShare, swipes: Bool) -> some View {
        let status = status(share)
        let row = MemberRow(name: names.display(share.memberId, me: myId), detail: status.detail,
                            badge: status.badge, badgeTone: status.tone,
                            badgeSpoken: status.badge == "Owes" ? "Owes you" : nil)
            .padding(.vertical, 2)
        if let payment = share.waitingPayment, canOpen(payment) {
            Button { sheet = .payment(payment) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the payment")
        } else if isMyDebt(share), swipes {
            // SwipeActionsRow handles the tap: a Button here would also open on a swipe.
            debtLabel(row)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens this debt")
                .accessibilityAction { open(share) }
        } else if isMyDebt(share) {
            debtButton(share, row)
        } else {
            row
        }
    }

    /// A debt of mine from an earlier round, shown with the other person's name.
    private func earlierDebtRow(_ share: JamiyaShare) -> some View {
        let iOwe = share.memberId == myId
        let badge: (text: String, tone: BadgeTone) = if let payment = share.waitingPayment {
            payment.receiverId == myId ? ("To check", .warning) : ("Sent", .info)
        } else {
            (iOwe ? "You owe" : "Owes", .danger)
        }
        return debtButton(share,
            MemberRow(name: names.name(iOwe ? share.creditorId : share.memberId),
                      detail: "\(amount) · round \(share.round)", badge: badge.text, badgeTone: badge.tone,
                      badgeSpoken: badge.text == "Owes" ? "Owes you" : nil)
                .padding(.vertical, 2))
    }

    private func open(_ share: JamiyaShare) { openDebt = JamiyaDebt(share, in: jamiya) }

    private func debtButton(_ share: JamiyaShare, _ row: some View) -> some View {
        Button { open(share) } label: { debtLabel(row) }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this debt")
    }

    private func debtLabel(_ row: some View) -> some View {
        HStack(spacing: Space.s12) {
            row
            BenahIconView(.chevron, size: 13).foregroundStyle(Color.benah.textTertiary)
        }
        .contentShape(Rectangle())
    }

    #if DEBUG
    /// Test builds only: move the start date back to see late payments, debts and the next round.
    private var testMenu: some View {
        Menu {
            Button("Move 1 day ahead") { moveDates(.day, 1) }
            Button("Move 4 days ahead (late becomes a debt)") { moveDates(.day, 4) }
            Button("Move 1 month ahead (next round)") { moveDates(.month, 1) }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
        }
        .accessibilityLabel("Test dates")
    }

    private func moveDates(_ component: Calendar.Component, _ value: Int) {
        Task {
            do {
                try await service?.moveDatesEarlier(jamiya.id, by: component, value)
                await service?.sendAutomaticNotices(jamiya.id)
            } catch {
                toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            }
        }
    }
    #endif

    // MARK: - Actions

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiya.id) { swaps = items }
        } catch {}
    }

    /// Automatic "due tomorrow" / "missed" notices + a phone reminder for my own payment.
    private func automaticReminders() async {
        guard let service else { return }
        await service.sendAutomaticNotices(jamiya.id)
        if iNeedToPay {
            await JamiyaReminders.scheduleDueReminder(for: jamiya)
        } else {
            JamiyaReminders.cancelDueReminder(for: jamiya)
        }
    }

    private func remind(_ ids: [String]) async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        await service.remind(ids, in: jamiya)
        toasts.show("Reminder sent to \(names.list(ids))", tone: .success, reduceMotion: reduceMotion)
    }
}
