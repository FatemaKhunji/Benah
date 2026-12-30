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
        case .everyonePaid, .allSettled: yourPayout
        case .unanswered:
            // The round below says "To check" or "Sent", and opens it.
            VStack(spacing: Space.s12) {
                InfoRow(label: "Total paid out", value: jamiya.totalPaidOut().formatted())
                yourPayoutRow
            }
            .benahCard()
        case .myMoneyOwed, .owedBetweenOthers:
            // The card above has the first of these amounts.
            let owed = [jamiya].moneyOwed(for: myId)
            debts("You owe", owed.iOwe)
            debts(owed.iOwe.isEmpty ? "You're owed" : "You're owed \(owed.totalOwedToMe.formatted())", owed.owedToMe)
        }
        rounds
        if state != .myMoneyOwed {
            Button("Start a new Jam'iya") { showCreate = true }
                .buttonStyle(.benah(.secondary))
                .disabled(session.currentUser?.isLimited == true)
        }
    }

    // MARK: - Money still owed

    @ViewBuilder private func debts(_ title: String, _ items: [JamiyaDebt]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text(title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { debt in
                    DebtRow(debt: debt, myId: myId, showsJamiya: false) { open(debt) }
                }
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
        if jamiya.turns[myId] != nil { yourPayoutRow.benahCard() }
    }

    @ViewBuilder private var yourPayoutRow: some View {
        if let turn = jamiya.turns[myId] {
            InfoRow(label: "Your payout", value: "\(jamiya.paidOut(inRound: turn).formatted()) · round \(turn)")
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
