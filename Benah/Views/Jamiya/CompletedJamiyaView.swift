// CompletedJamiyaView.swift
// Figma: CompletedJamiya_FatimaAlrafaei_202406461
// Task: J6 · Member waiting, leave & completed
//
// Summary once every round has been paid out.

import SwiftUI

struct CompletedJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @State private var showCreate = false
    @State private var showMoneyOwed = false
    @State private var sheet: JamiyaPaymentSheet?

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaTitle(title: jamiya.name, badge: "Completed", badgeTone: .success)

                if let myId {
                    moneyStillOwed(myId)
                    ForEach(jamiya.paymentsToAnswer(by: myId)) { payment in
                        Button("Check \(names.firstName(payment.payerId))'s payment") { sheet = .payment(payment) }
                            .buttonStyle(.benah(.primary))
                    }
                    MoneyOwedRows(jamiya: jamiya, myId: myId) { showMoneyOwed = true }
                }

                VStack(spacing: Space.s8) {
                    BenahIconView(.trophy, size: 28)
                        .foregroundStyle(Color.benah.jamiya)
                        .frame(width: 56, height: 56)
                        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("All \(jamiya.memberCount) rounds completed")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("\(jamiya.shortMonth(ofRound: 1)) – \(jamiya.shortMonth(ofRound: jamiya.memberCount))\(openDebts.isEmpty ? " · every member received their payout" : "")")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(Space.s20)
                .frame(maxWidth: .infinity)
                .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .accessibilityElement(children: .combine)

                VStack(spacing: Space.s12) {
                    InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
                    InfoRow(label: "Payout per round", value: jamiya.payout.formatted())
                    InfoRow(label: "Total paid out", value: (jamiya.payout * jamiya.memberCount).formatted())
                    if let myId, let turn = jamiya.turns[myId] {
                        InfoRow(label: "Your payout", value: jamiya.roundText(turn), valueColor: Color.benah.jamiya)
                    }
                }
                .benahCard()

                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("All \(jamiya.memberCount) rounds").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    ForEach(jamiya.allRounds, id: \.self) { round in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(jamiya.recipient(ofRound: round).map { names.display($0, me: myId) } ?? "–")
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Text(jamiya.roundText(round))
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                            Spacer()
                            let owed = openDebts.filter { $0.round == round }.count
                            if owed == 0 {
                                StatusBadge("Done", tone: .success).lineLimit(1).fixedSize()
                            } else {
                                StatusBadge("\((jamiya.monthlyContribution * owed).formatted()) owed", tone: .warning).lineLimit(1).fixedSize()
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .benahCard()

                Button("Start a new Jam'iya") { showCreate = true }
                    .buttonStyle(.benah(.secondary))
                    .disabled(session.currentUser?.isLimited == true)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow()
        }
        .navigationDestination(isPresented: $showMoneyOwed) { MoneyOwedView(jamiya: jamiya, myId: myId ?? "") }
        .onChange(of: NotificationRouter.shared.pendingMoneyOwedJamiyaId, initial: true) { _, id in
            guard id == jamiya.id else { return }
            NotificationRouter.shared.pendingMoneyOwedJamiyaId = nil
            showMoneyOwed = true
        }
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        // Weekly reminders go on until every debt is settled.
        .task(id: jamiya.id) {
            guard let me = session.currentUser else { return }
            await JamiyaService(store: session.store, me: me).sendPaymentNotices(jamiya)
        }
    }

    private var openDebts: [JamiyaShare] { jamiya.ledger().openDebts }

    /// What I still owe after the last round.
    @ViewBuilder private func moneyStillOwed(_ myId: String) -> some View {
        let mine = openDebts.filter { $0.memberId == myId && $0.needsPayment }
        if let first = mine.first {
            NoticeCard(icon: .clock, title: "Completed, money still owed",
                       message: mine.count == 1
                           ? "You owe \(names.firstName(first.creditorId)) \(jamiya.monthlyContribution.formatted()) from round \(first.round). Reminders continue until it's settled."
                           : "You owe \((jamiya.monthlyContribution * mine.count).formatted()) from \(mine.count) rounds. Reminders continue until it's settled.",
                       tone: .warning)
            Button("Record my repayment") {
                if mine.count == 1 { sheet = .record(first) } else { showMoneyOwed = true }
            }
            .buttonStyle(.benah(.primary))
        }
    }
}
