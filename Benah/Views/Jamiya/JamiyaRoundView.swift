// JamiyaRoundView.swift
// Task: J7 · Active round & reminders
//
// One round that is over: whose payout it was, and what happened with each payment.
// Opened from Turns & swaps, the Earlier rounds row and the finished page.
// The payment rows (ShareRow) are the same ones as in Payments this round.

import SwiftUI

struct JamiyaRoundView: View {
    /// Starts with the Jam'iya from the page before it, then listens itself: that page stops listening while this one covers it.
    @State private var jamiya: Jamiya
    let round: Int
    let myId: String

    @State private var sheet: JamiyaPaymentSheet?
    @State private var openDebt: JamiyaDebt?

    private var names: MemberNames { MemberNames.shared }

    init(jamiya: Jamiya, round: Int, myId: String) {
        _jamiya = State(initialValue: jamiya)
        self.round = round
        self.myId = myId
    }

    var body: some View {
        let shares = jamiya.ledger().shares(inRound: round)
        // A payment to check that no row shows (only if two were sent for the same share).
        let otherChecks = jamiya.paymentsToAnswer(by: myId, notIn: shares).filter { $0.round == round }
        let opens = !otherChecks.isEmpty || shares.contains { action($0) != nil }
        ScrollView {
            VStack(spacing: Space.s20) {
                header
                if !shares.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s12) {
                        ForEach(shares) { share in
                            let action = action(share)
                            ShareRow(jamiya: jamiya, share: share, myId: myId, isPast: true, action: action, keepsArrowSpace: opens) {
                                open(action, share)
                            }
                        }
                        ForEach(otherChecks) { payment in
                            PaymentToCheckRow(jamiya: jamiya, payment: payment, myId: myId) { sheet = .payment(payment) }
                        }
                    }
                    .benahCard()
                }
            }
            .padding(Space.s20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Round \(round)")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        .debtSheet($openDebt, in: [jamiya], myId: myId)
        .keepsUpToDate($jamiya)
    }

    private var header: some View {
        let receiver = jamiya.recipient(ofRound: round)
        return VStack(spacing: 2) {
            Text(jamiya.longMonth(ofRound: round)).benahFont(.captionStrong).foregroundStyle(Color.benah.textSecondary)
            Text(jamiya.payout.formatted())
                .benahFont(.amountXL).foregroundStyle(Color.benah.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("to \(receiver == myId ? "you" : receiver.map(names.name) ?? "–")")
                .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func action(_ share: JamiyaShare) -> JamiyaShare.Action? {
        jamiya.action(for: share, by: myId, opensPaid: true)
    }

    private func open(_ action: JamiyaShare.Action?, _ share: JamiyaShare) {
        switch action {
        case .payment(let payment): sheet = .payment(payment)
        case .debt, .cover, .receive: openDebt = JamiyaDebt(share, in: jamiya)
        case nil: break
        }
    }
}

extension View {
    /// Keeps a pushed page's own copy of the Jam'iya live.
    func keepsUpToDate(_ jamiya: Binding<Jamiya>) -> some View { modifier(KeepsUpToDate(jamiya: jamiya)) }
}

private struct KeepsUpToDate: ViewModifier {
    @Binding var jamiya: Jamiya
    @Environment(AppSession.self) private var session

    func body(content: Content) -> some View {
        content.task {
            guard let me = session.currentUser else { return }
            let service = JamiyaService(store: session.store, me: me)
            while !Task.isCancelled {
                do {
                    for try await latest in service.watch(jamiya.id) {
                        guard let latest else { continue }
                        jamiya = latest
                        await MemberNames.shared.load(latest.memberIds, from: session.store)
                    }
                    return
                } catch {
                    try? await Task.sleep(for: .seconds(5)) // no connection: keep what's shown and try again
                }
            }
        }
    }
}

// MARK: - One payment in a round

/// What a payment row says: the small line, the badge, and the badge in full for VoiceOver.
struct ShareLine: Equatable {
    var detail: String
    var badge: String
    var tone: BadgeTone
    var spoken: String? = nil
    /// How it was paid, when `detail` says so.
    var method: JamiyaPayment.Method? = nil

    /// `isPast`: the round is over, so a paid row says when and how.
    init(_ share: JamiyaShare, in jamiya: Jamiya, me: String?, isPast: Bool, name: (String) -> String) {
        func first(_ id: String) -> String { name(id).split(separator: " ").first.map(String.init) ?? name(id) }
        let amount = jamiya.monthlyContribution.formatted()
        // The receiver has the money, whatever the member still owes the person who covered.
        if let person = share.coveredBy {
            (detail, badge, tone) = ("Covered by \(person == me ? "you" : first(person))", "Paid", .success)
            return
        }
        switch share.state {
        case .paid:
            let paid = isPast ? share.paidBy.map { "\($0.sentAt.benahDayMonth) · \($0.method.title)" } : nil
            (detail, badge, tone) = (paid ?? amount, "Paid", .success)
            method = isPast ? share.paidBy?.method : nil
        case .forgiven:
            (detail, badge, tone) = (isPast ? "Forgiven" : "Forgiven by \(first(share.creditorId))", "Settled", .success)
        case .cancelled:
            (detail, badge, tone) = (share.owedTheSame(me: me, name: name), "Settled", .success)
        case .waiting(let payment):
            let toCheck = me.map { jamiya.canAnswer(payment, by: $0) } ?? false
            let covering = payment.kind == .cover ? "Covered by \(payment.payerId == me ? "you" : first(payment.payerId))" : nil
            // "To check" already says that I haven't confirmed it.
            detail = payment.receiverId == me ? covering ?? amount
                : [covering, jamiya.waitingText(for: payment, me: me, receiver: first(payment.receiverId))].compactMap(\.self).joined(separator: ". ")
            (badge, tone) = toCheck ? ("To check", .warning) : ("Sent", .info)
        case .owed:
            detail = amount
            tone = .danger
            if share.memberId == me {
                badge = "You owe"
                spoken = "You owe \(first(share.creditorId))"
            } else {
                badge = "Owes"
                let creditor = first(share.creditorId) == first(share.memberId) ? name(share.creditorId) : first(share.creditorId)
                spoken = "Owes \(share.creditorId == me ? "you" : creditor)"
            }
        case .late(let daysLeft):
            (detail, badge, tone) = ("\(daysLeft) day\(daysLeft == 1 ? "" : "s") left", share.rejected == nil ? "Late" : "Not received", .danger)
        case .unpaid:
            (detail, badge, tone) = (amount, share.rejected == nil ? "Unpaid" : "Not received", share.rejected == nil ? .warning : .danger)
        }
    }
}

/// One member's payment: in Payments this round and in a round that is over.
struct ShareRow: View {
    let jamiya: Jamiya
    let share: JamiyaShare
    let myId: String?
    var isPast = false
    /// What a tap opens. Nil: nothing, and no arrow.
    let action: JamiyaShare.Action?
    /// Another row in the list has an arrow: keep its space, so the badges line up.
    let keepsArrowSpace: Bool
    /// Inside SwipeActionsRow, which handles the tap: a Button here would also open on a swipe.
    var swipes = false
    let open: () -> Void

    private var hint: String {
        switch action {
        case .payment: "Opens the payment"
        case .debt: "Opens this debt"
        case .cover: "Opens covering this payment"
        case .receive: "Opens this payment, to say you got it in cash"
        case nil: ""
        }
    }

    var body: some View {
        let names = MemberNames.shared
        let line = ShareLine(share, in: jamiya, me: myId, isPast: isPast, name: names.name)
        let row = HStack(spacing: Space.s8) {
            MemberRow(name: names.you(share.memberId, me: myId), detail: line.detail, badge: line.badge, badgeTone: line.tone,
                      badgeSpoken: line.spoken, avatarName: names.name(share.memberId), detailMethod: line.method)
                .padding(.vertical, 2)
            if action != nil || keepsArrowSpace { RowArrow().opacity(action == nil ? 0 : 1) }
        }
        .contentShape(Rectangle())
        if action == nil {
            row
        } else if swipes {
            row.accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(hint)
                .accessibilityAction { open() }
        } else {
            Button(action: open) { row }.buttonStyle(.plain).accessibilityHint(hint)
        }
    }
}

/// A payment waiting for my answer. Tap to check it.
struct PaymentToCheckRow: View {
    let jamiya: Jamiya
    let payment: JamiyaPayment
    let myId: String?
    let open: () -> Void

    var body: some View {
        let names = MemberNames.shared
        let whom = payment.receiverId == myId ? "you" : names.firstName(payment.receiverId)
        Button(action: open) {
            HStack(spacing: Space.s8) {
                MemberRow(name: names.name(payment.payerId), detail: "Paid \(whom) \(jamiya.monthlyContribution.formatted())",
                          badge: "To check", badgeTone: .warning)
                    .padding(.vertical, 2)
                RowArrow()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the payment")
    }
}

/// The small arrow at the end of a row that opens something.
struct RowArrow: View {
    var body: some View {
        BenahIconView(.chevron, size: 13).foregroundStyle(Color.benah.textTertiary).accessibilityHidden(true)
    }
}

/// A round in a list: "Round 2 · Jan 2027", who received it, and what is still open.
struct RoundRow: View {
    let jamiya: Jamiya
    let round: Int
    let myId: String
    /// The finished page lists my debts above the rounds: the rows don't repeat them.
    var showsMyDebts = true
    let open: () -> Void

    private var badge: (text: String, tone: BadgeTone) {
        let unpaid = jamiya.unpaidCount(inRound: round)
        let unanswered = jamiya.unansweredCount(inRound: round)
        let count: (String, BadgeTone) = unpaid > 0 ? ("\(unpaid) unpaid", .warning)
            : unanswered > 0 ? ("\(unanswered) not confirmed", .info) : ("Settled", .success)
        let earlier = jamiya.earlierRounds(for: myId)
        guard showsMyDebts else {
            // Only what isn't above: a payment that waits for its answer, but isn't a debt of mine or to me.
            let waiting = earlier.items.filter { item in
                item.round == round && !(item.share.isOpenDebt && [item.share.memberId, item.share.creditorId].contains(myId))
            }
            if waiting.contains(where: \.opensPayment) { return ("To check", .warning) }
            return waiting.isEmpty ? count : ("Sent", .info)
        }
        switch earlier.status(ofRound: round) {
        case .toCheck: return ("To check", .warning)
        case .iOwe: return ("You owe", .danger)
        case .sent: return ("Sent", .info)
        case .stillOwed, nil: return count
        }
    }

    var body: some View {
        // From before payments were recorded: there is nothing to open.
        let opens = jamiya.hasRecord(ofRound: round)
        let receiver = jamiya.recipient(ofRound: round)
        Button(action: open) {
            HStack(spacing: Space.s8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(jamiya.roundText(round)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("To \(receiver == myId ? "you" : receiver.map(MemberNames.shared.name) ?? "–")")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s8)
                StatusBadge(badge.text, tone: badge.tone).lineLimit(1).fixedSize()
                RowArrow().opacity(opens ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(opens)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(opens ? .isButton : [])
        .accessibilityHint(opens ? "Opens this round" : "")
    }
}
