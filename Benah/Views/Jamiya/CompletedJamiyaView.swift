// CompletedJamiyaView.swift
// Figma: CompletedJamiya_FatimaAlrafaei_202406461
// Task: J6 · Member waiting, leave & completed
//
// After the last round. While I owe or am owed money: each debt once, then the rounds.
// The card at the top says how it ended.

import SwiftUI

struct CompletedJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @State private var showCreate = false
    @State private var openRound: Int?
    @State private var sheet: JamiyaPaymentSheet?
    @State private var openDebt: JamiyaDebt?

    private var myId: String { session.currentUser?.id ?? "" }

    var body: some View {
        let state = jamiya.finishedState(for: myId)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaPageCard(jamiya: jamiya, myId: myId).jamiyaPageCard(jamiya.id)
                VStack(alignment: .leading, spacing: Space.s16) { belowCard(state) }
                    .walletPageDetails(jamiya.id)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .toolbar {
            JamiyaBarTitle(jamiya: jamiya, myId: myId)
            // A finished Jam'iya can still have money owed, so Report a problem stays here
            // (30 Dec, Sarah).
            ToolbarItem(placement: .topBarTrailing) {
                GroupMenu(groupId: jamiya.id, groupName: jamiya.name, module: .jamiya,
                          showsJamiyaRules: true, memberIds: jamiya.memberIds)
            }
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow()
        }
        .navigationDestination(item: $openRound) { JamiyaRoundView(jamiya: jamiya, round: $0, myId: myId) }
        // Opened from a debt notification: the debts are already on this page.
        .onChange(of: NotificationRouter.shared.pendingMoneyOwedJamiyaId, initial: true) { _, id in
            if id == jamiya.id { NotificationRouter.shared.pendingMoneyOwedJamiyaId = nil }
        }
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        .opensNotifiedPayment(in: jamiya, myId: myId, sheet: $sheet)
        .debtSheet($openDebt, in: [jamiya])
        // Weekly reminders go on until every debt is settled.
        .task(id: jamiya.id) {
            guard let me = session.currentUser else { return }
            await JamiyaService(store: session.store, me: me).sendPaymentNotices(jamiya)
        }
    }

    @ViewBuilder private func belowCard(_ state: Jamiya.FinishedState) -> some View {
        switch state {
        // Not confirmed yet: the round below says "To check" or "Sent", and opens it.
        case .everyonePaid, .allSettled, .unanswered: yourPayout
        case .myMoneyOwed, .owedBetweenOthers: debts
        }
        rounds
        if state != .myMoneyOwed {
            Button("Start a new Jam'iya") { showCreate = true }
                .buttonStyle(.benah(.secondary))
                .disabled(session.currentUser?.isLimited == true)
        }
    }

    // MARK: - Money still owed

    /// One row for each debt, what I owe first.
    @ViewBuilder private var debts: some View {
        let owed = [jamiya].moneyOwed(for: myId), items = owed.iOwe + owed.owedToMe
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                ForEach(items) { debt in DebtSentenceRow(debt: debt, myId: myId) { open(debt) } }
            }
            .benahCard()
        }
    }

    /// The debt's sheet, or straight to the confirm form when its payment waits for my answer.
    private func open(_ debt: JamiyaDebt) {
        if let payment = debt.share.waitingPayment, jamiya.canAnswer(payment, by: myId) {
            sheet = .payment(payment)
        } else {
            openDebt = debt
        }
    }

    @ViewBuilder private var yourPayout: some View {
        if let turn = jamiya.turns[myId] {
            InfoRow(label: "Your payout", value: "\(jamiya.paidOut(inRound: turn).formatted()) · round \(turn)").benahCard()
        }
    }

    private var rounds: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("All \(jamiya.memberCount) rounds").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(jamiya.allRounds, id: \.self) { round in
                RoundRow(jamiya: jamiya, round: round, myId: myId, showsMyDebts: false,
                         keepsArrowSpace: jamiya.allRounds.contains { jamiya.hasRecord(ofRound: $0) }) { openRound = round }
            }
        }
        .benahCard()
    }
}

/// "You owe Sarah aljannusani", or "Sarah aljannusani owes you", with how much and from which round under it.
private struct DebtSentenceRow: View {
    let debt: JamiyaDebt
    let myId: String
    let open: () -> Void

    var body: some View {
        let share = debt.share
        let iOwe = share.memberId == myId
        let person = MemberNames.shared.name(iOwe ? share.creditorId : share.memberId)
        let waiting = share.waitingPayment.map { $0.receiverId == myId ? " ·\u{a0}to\u{a0}check" : " ·\u{a0}sent" } ?? ""
        let amount = Text(debt.amount.short)
            .font(BenahTextStyle.captionStrong.font)
            .foregroundStyle(iOwe ? Color.benah.danger : Color.benah.textPrimary)
        Button(action: open) {
            HStack(spacing: Space.s12) {
                AvatarView(initials: person.initials)
                VStack(alignment: .leading, spacing: 2) {
                    WholeWords(text: iOwe ? "You owe \(person)" : "\(person) owes you", style: .bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("\(amount) · Round \(share.round)\(waiting)")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowArrow()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(iOwe ? "You owe \(person)" : "\(person) owes you") \(debt.amount.formatted()), round \(share.round)\(waiting)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens this debt")
    }
}
