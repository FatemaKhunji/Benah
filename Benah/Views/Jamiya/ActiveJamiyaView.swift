// ActiveJamiyaView.swift
// Figma: Active-Round1HostUnpaid, Active-AfterYourPayment, ReminderSentToAhmedSalehAndAliMansoor,
//        ReminderSentToZainabIsa (all _FatimaAhmed_202407451)
// Task: J7 · Active round & reminders
//
// The running Jam'iya: who receives this round, who has paid, pay your share
// (simulated), remind unpaid members, and the full payout schedule.
// Payment note: this uses a simple simulated payment. When the shared payment
// flow (P1) is ready, `pay(method:)` is the one place to switch over.

import SwiftUI

struct ActiveJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var swaps: [SwapRequest] = []
    @State private var choosePayment = false
    @State private var confirmNextRound = false
    @State private var busy = false
    @State private var showSchedule = false
    @State private var memberToMarkPaid: String?

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { jamiya.isHost(myId) }
    private var round: Int { jamiya.currentRound }
    private var recipient: String? { jamiya.recipient(ofRound: round) }
    private var iHavePaid: Bool { myId.map { jamiya.hasPaid($0) } ?? false }
    private var unpaid: [String] { jamiya.joinedIds.filter { !jamiya.hasPaid($0) } }
    private var isLastRound: Bool { round >= jamiya.memberCount }
    private var recipientName: String { recipient.map { names.name($0) } ?? "the member" }
    private var recipientDisplay: String { recipient.map { names.display($0, me: myId) } ?? "–" }
    private func shortDay(_ date: Date) -> String {
        date.benahShortDay
    }
    private var nextRoundMessage: String {
        if isLastRound { return "Confirm that \(recipientName) received the final payout." }
        return "Confirm that \(recipientName) received \(jamiya.payout.formatted()). Everyone will be asked to pay for round \(round + 1)."
    }
    private var contributionLine: String {
        let amount = jamiya.monthlyContribution.formatted()
        return iHavePaid ? "\(amount) · paid for round \(round)" : "\(amount) · due \(shortDay(jamiya.dueDate(ofRound: round)))"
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
                keyDates
                SwapBanners(jamiya: jamiya, swaps: swaps, myId: myId)
                roundCard
                contributionCard
                paymentsCard
                if isHost { hostRoundCard }
                PayoutScheduleCard(jamiya: jamiya, myId: myId, actionTitle: "Swaps") { showSchedule = true }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .navigationDestination(isPresented: $showSchedule) {
            ScheduleSwapsView(jamiyaId: jamiya.id)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya)
            }
        }
        .confirmationDialog("Pay \(jamiya.monthlyContribution.formatted())", isPresented: $choosePayment,
                            titleVisibility: .visible) {
            Button("Apple Pay") { Task { await pay(.applePay) } }
            Button("BenefitPay") { Task { await pay(.benefitPay) } }
            Button("Debit or credit card") { Task { await pay(.card) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is a simulated payment. No real money is taken.")
        }
        .alert(isLastRound ? "Finish \(jamiya.name)?" : "Start round \(round + 1)?", isPresented: $confirmNextRound) {
            Button(isLastRound ? "Finish" : "Start round \(round + 1)") { Task { await nextRound() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(nextRoundMessage)
        }
        .alert("Mark \(memberToMarkPaid.map { names.name($0) } ?? "") as paid?",
               isPresented: Binding(get: { memberToMarkPaid != nil }, set: { if !$0 { memberToMarkPaid = nil } })) {
            Button("Mark as paid") {
                if let uid = memberToMarkPaid { Task { await markPaid(uid) } }
            }
            Button("Cancel", role: .cancel) { memberToMarkPaid = nil }
        } message: {
            Text("Use this when they paid you in cash or by bank transfer. They'll be told.")
        }
        .task(id: jamiya.id) { await listenSwaps() }
        .task(id: "\(jamiya.id)-\(round)-\(iHavePaid)") { await automaticReminders() }
    }

    // MARK: - Round summary (navy card)

    private var roundCard: some View {
        let progress = Double(jamiya.paidCount) / Double(max(jamiya.joinedIds.count, 1))
        return VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text("Round \(round) of \(jamiya.memberCount) · \(jamiya.longMonth(ofRound: round))")
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.brandSaffron)
                Spacer()
                if isHost {
                    Text("Host view").benahFont(.caption).foregroundStyle(Color.benah.textOnBrandMuted)
                }
            }
            Text("Payout to \(recipientDisplay) on \(shortDay(jamiya.date(ofRound: round)))")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textOnBrand)
            Text(jamiya.payout.formatted())
                .benahFont(.amountXL)
                .foregroundStyle(Color.benah.textOnBrand)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("Expected payout").benahFont(.caption).foregroundStyle(Color.benah.textOnBrandMuted)
            ProgressView(value: progress)
                .tint(Color.benah.brandSaffron)
                .accessibilityHidden(true)
            HStack {
                Text("Collected \(jamiya.collectedThisRound.formatted())")
                Spacer()
                Text("\(jamiya.paidCount) of \(jamiya.joinedIds.count) paid")
            }
            .benahFont(.captionStrong)
            .foregroundStyle(Color.benah.textOnBrand)
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.brandNavySolid, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Key dates (my payout · payout amount)

    private var keyDates: some View {
        HStack(spacing: Space.s12) {
            dateTile(title: "Your payout",
                     value: myTurn.map { shortDay(jamiya.date(ofRound: $0)) } ?? "–",
                     detail: myTurn.map { "Round \($0)" } ?? "No turn")
            dateTile(title: "Payout per turn", value: jamiya.payout.formatted(),
                     detail: "\(jamiya.monthlyContribution.formatted()) a month")
        }
    }

    private var myTurn: Int? { myId.flatMap { jamiya.turns[$0] } }

    private func dateTile(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).benahFont(.overline).foregroundStyle(Color.benah.jamiya)
            Text(value).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                .minimumScaleFactor(0.7).lineLimit(1)
            Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .benahCard(padding: Space.s12)
        .accessibilityElement(children: .combine)
    }

    /// Host only, for unpaid members: Remind · Mark as paid (paid outside the app).
    private func paymentActions(for uid: String) -> [SwipeAction] {
        guard isHost, !jamiya.hasPaid(uid) else { return [] }
        var actions: [SwipeAction] = []
        if uid != myId {
            actions.append(SwipeAction(title: "Remind", icon: .bell, tint: Color.benah.warning) {
                Task { await remind([uid]) }
            })
        }
        actions.append(SwipeAction(title: "Paid", icon: .check, tint: Color.benah.success) {
            memberToMarkPaid = uid
        })
        return actions
    }

    /// Paid · Unpaid (before the due date) · Late (after it)
    private func paymentBadge(_ uid: String) -> (text: String, tone: BadgeTone) {
        if jamiya.hasPaid(uid) { return ("Paid", .success) }
        if jamiya.isLate(uid) { return ("Late", .danger) }
        return ("Unpaid", .warning)
    }

    // MARK: - My contribution

    private var contributionCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                BenahIconView(.card, size: 20)
                    .foregroundStyle(Color.benah.jamiya)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your contribution").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(contributionLine)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                StatusBadge(paymentBadge(myId ?? "").text, tone: paymentBadge(myId ?? "").tone)
            }
            if !iHavePaid {
                Button("Pay \(jamiya.monthlyContribution.formatted())") { choosePayment = true }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy)
            }
        }
        .benahCard()
    }

    // MARK: - Payments this round

    private var paymentsCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Payments this round").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Text("Round \(round)").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            ForEach(jamiya.joinedIds, id: \.self) { uid in
                SwipeActionsRow(actions: paymentActions(for: uid)) {
                    MemberRow(name: names.display(uid, me: myId),
                              detail: jamiya.monthlyContribution.formatted(),
                              badge: paymentBadge(uid).text, badgeTone: paymentBadge(uid).tone)
                        .padding(.vertical, 2)
                }
            }
            if isHost && !unpaid.isEmpty {
                Text("Swipe left on an unpaid member to remind them or mark them as paid.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textTertiary)
            }
            let others = unpaid.filter { $0 != myId }
            if isHost && !others.isEmpty {
                Button("Remind \(others.count) unpaid member\(others.count == 1 ? "" : "s")") {
                    Task { await remind(others) }
                }
                .buttonStyle(.benah(.secondary))
                .disabled(busy)
            }
        }
        .benahCard()
    }

    // MARK: - Host: close the round

    private var hostRoundCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(unpaid.isEmpty ? "Everyone has paid round \(round)" : "\(unpaid.count) still to pay")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(unpaid.isEmpty
                 ? "Once \(recipientName) has received the payout, move to the next round."
                 : "You can move on when everyone has paid this round.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Button(isLastRound ? "Finish Jam'iya" : "Start round \(round + 1)") { confirmNextRound = true }
                .buttonStyle(.benah(.primary))
                .disabled(!unpaid.isEmpty || busy)
        }
        .benahCard()
    }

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
        if iHavePaid {
            JamiyaReminders.cancelDueReminder(for: jamiya)
        } else {
            await JamiyaReminders.scheduleDueReminder(for: jamiya)
        }
    }

    private func markPaid(_ uid: String) async {
        guard let service else { return }
        memberToMarkPaid = nil
        busy = true
        defer { busy = false }
        do {
            try await service.markPaidOutside(uid, in: jamiya.id)
            toasts.show("\(names.name(uid)) marked as paid", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func pay(_ method: PaymentRecord.Method) async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.pay(jamiya.id, method: method)
            toasts.show("Payment successful · round \(round)", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func remind(_ ids: [String]) async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        await service.remind(ids, in: jamiya)
        toasts.show("Reminder sent to \(names.list(ids))", tone: .success, reduceMotion: reduceMotion)
    }

    private func nextRound() async {
        guard let service else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.nextRound(jamiya.id)
            toasts.show(isLastRound ? "\(jamiya.name) is complete" : "Round \(round + 1) has started",
                        tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
