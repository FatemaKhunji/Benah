// CompletedJamiyaView.swift
// Figma: CompletedJamiya_FatimaAlrafaei_202406461
// Task: J6 · Member waiting, leave & completed
//
// After the last round. While I owe or am owed money: each debt once, then the rounds.
// Once everything is settled: the trophy and a short summary.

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
        let isSettled = state == .everyonePaid || state == .allSettled
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaTitle(title: jamiya.name, badge: isSettled ? "Completed" : "Money still owed",
                            badgeTone: isSettled ? .success : .warning)
                if isSettled {
                    trophy(state == .everyonePaid ? "Everyone is paid" : "All settled")
                    summary
                } else {
                    let owed = [jamiya].moneyOwed(for: myId)
                    debts("You owe \(owed.totalIOwe.formatted())", owed.iOwe)
                    debts("You're owed \(owed.totalOwedToMe.formatted())", owed.owedToMe)
                }
                // The host answers for someone else; my own are in the debts above.
                let checks = CoverDebts(toCheck: jamiya.coverDebts(for: myId).toCheck.filter { $0.creditorId != myId })
                CoverDebtsRow(debts: checks, myId: myId) {
                    if let payment = checks.toCheck.first?.waitingPayment { sheet = .payment(payment) }
                }
                rounds
                if state != .myMoneyOwed {
                    Button("Start a new Jam'iya") { showCreate = true }
                        .buttonStyle(.benah(.secondary))
                        .disabled(session.currentUser?.isLimited == true)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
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
        .debtSheet($openDebt, in: [jamiya])
        // Weekly reminders go on until every debt is settled.
        .task(id: jamiya.id) {
            guard let me = session.currentUser else { return }
            await JamiyaService(store: session.store, me: me).sendPaymentNotices(jamiya)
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

    // MARK: - All settled

    private func trophy(_ text: String) -> some View {
        VStack(spacing: Space.s8) {
            BenahIconView(.trophy, size: 28)
                .foregroundStyle(Color.benah.jamiya)
                .frame(width: 56, height: 56)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(text)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Text("\(jamiya.shortMonth(ofRound: 1)) – \(jamiya.shortMonth(ofRound: jamiya.memberCount))")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(Space.s20)
        .frame(maxWidth: .infinity)
        .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var summary: some View {
        VStack(spacing: Space.s12) {
            InfoRow(label: "Total paid out", value: jamiya.totalPaidOut().formatted())
            if let turn = jamiya.turns[myId] {
                InfoRow(label: "Your payout", value: "\(jamiya.paidOut(inRound: turn).formatted()) · round \(turn)")
            }
        }
        .benahCard()
    }

    private var rounds: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("All \(jamiya.memberCount) rounds").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(jamiya.allRounds, id: \.self) { round in
                RoundRow(jamiya: jamiya, round: round, myId: myId, showsMyDebts: false) { openRound = round }
            }
        }
        .benahCard()
    }
}
