// EarlierRoundsView.swift
// Task: J7 · Active round & reminders
//
// The rounds that are over: "Round 2 of 6" on the Jam'iya's card opens the list of all of them.
// When one of them needs me (a payment to check, or a debt of mine), a quiet row says so and opens
// that round, or the list when there are several.
// What others owe me is in Profile → Money owed.

import SwiftUI

/// The row between the round card and Payments this round. Not shown when there is nothing to do.
struct EarlierRoundsRow: View {
    let summary: EarlierRounds
    let open: () -> Void

    private var status: (text: String, color: Color)? {
        switch summary.status {
        case .toCheck(let count): ("\(count) to check", Color.benah.textSecondary)
        case .iOwe(let people):
            (people.count == 1 ? "You owe \(MemberNames.shared.firstName(people[0]))" : "You owe \(people.count) people", Color.benah.danger)
        // Nothing for me to do: it's in the list behind the card's round.
        case .sent, .stillOwed, nil: nil
        }
    }

    var body: some View {
        if let status { QuietRow(title: "Earlier rounds", status: status.text, color: status.color, open: open) }
    }
}

/// What I owe whoever covered a payment of mine, or a repayment to check. Between the round
/// card and Earlier rounds; one row at most.
struct CoverDebtsRow: View {
    let debts: CoverDebts
    let myId: String
    let open: () -> Void

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        switch debts.status {
        case .toCheck(let payment):
            QuietRow(title: "\(names.firstName(payment.payerId)) repaid \(payment.receiverId == myId ? "you" : names.firstName(payment.receiverId))",
                     status: "To check", color: Color.benah.textSecondary, open: open)
        case .iOwe(let people):
            QuietRow(title: "Covered for you",
                     status: people.count == 1 ? "You owe \(names.firstName(people[0]))" : "You owe \(people.count) people",
                     color: Color.benah.danger, open: open)
        case .sent:
            QuietRow(title: "Covered for you", status: "Sent", color: Color.benah.textSecondary, open: open)
        case nil: EmptyView()
        }
    }
}

/// One line in a card: what it is, how it stands, and an arrow.
struct QuietRow: View {
    let title: String
    let status: String
    let color: Color
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s8) {
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    .layoutPriority(1)
                Spacer(minLength: Space.s8)
                Text(status).benahFont(.caption).foregroundStyle(color)
                RowArrow()
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .contentShape(Rectangle())
            .benahCard()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Every round that is over, newest first. A round that gets settled stays in the list, as Settled.
struct EarlierRoundsView: View {
    @State private var jamiya: Jamiya
    @State private var openRound: Int?
    let myId: String

    init(jamiya: Jamiya, myId: String) {
        _jamiya = State(initialValue: jamiya)
        self.myId = myId
    }

    var body: some View {
        let rounds = jamiya.roundsOver
        ScrollView {
            VStack(spacing: Space.s16) {
                ForEach(rounds, id: \.self) { round in
                    RoundRow(jamiya: jamiya, round: round, myId: myId,
                             keepsArrowSpace: rounds.contains { jamiya.hasRecord(ofRound: $0) }) { openRound = round }
                }
            }
            .benahCard()
            .padding(Space.s20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Earlier rounds")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openRound) { JamiyaRoundView(jamiya: jamiya, round: $0, myId: myId) }
        .keepsUpToDate($jamiya)
    }
}
