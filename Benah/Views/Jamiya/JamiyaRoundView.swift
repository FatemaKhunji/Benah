// JamiyaRoundView.swift
// Task: J7 · Active round & reminders
//
// One round that is over: whose payout it was, and what happened with each payment.
// Opened from Turns & swaps, the Earlier rounds row and the finished page.
// The members are in the same red, yellow and green sections as on the Jam'iya's own page.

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
        ScrollView {
            VStack(spacing: Space.s16) {
                card(shares)
                sections(shares, otherChecks)
            }
            .padding(Space.s20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Round \(round)")
        .navigationBarTitleDisplayMode(.inline)
        .jamiyaPaymentSheets(jamiya, sheet: $sheet)
        .debtSheet($openDebt, in: [jamiya], myId: myId)
        .keepsUpToDate($jamiya)
    }

    /// Like the card of a running Jam'iya.
    private func card(_ shares: [JamiyaShare]) -> some View {
        let receiver = jamiya.recipient(ofRound: round).map { MemberNames.shared.display($0, me: myId) } ?? "–"
        let done = shares.filter(\.isSettledForReceiver).count
        return JamiyaCardFace(amount: jamiya.payout, caption: "to \(receiver)",
                              progress: CardProgress(done: shares.isEmpty ? 1 : done, total: max(shares.count, 1),
                                                     left: shares.isEmpty ? "" : "\(done) of \(shares.count) settled",
                                                     right: "\(jamiya.monthlyContribution.short) each")) {
            CardPillView(text: jamiya.longMonth(ofRound: round), icon: .calendar)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background { JamiyaCardBack(opened: 1) }
        .accessibilityElement(children: .combine)
    }

    /// Red, yellow and green, like the members on the Jam'iya's own page.
    @ViewBuilder private func sections(_ shares: [JamiyaShare], _ otherChecks: [JamiyaPayment]) -> some View {
        let rows = shares.map { share in
            (share: share, mark: MemberPaymentMark(share, toCheck: share.waitingPayment.map { jamiya.canAnswer($0, by: myId) } ?? false))
        }
        // One arrow anywhere: every row keeps the space, so all the marks line up.
        let opens = !otherChecks.isEmpty || rows.contains { action($0.share) != nil }
        ForEach(MemberPaymentMark.Section.allCases, id: \.self) { section in
            let items = rows.filter { $0.mark.section == section }
            let checks = section == .pending ? otherChecks : []
            if !items.isEmpty || !checks.isEmpty {
                VStack(spacing: Space.s16) {
                    ForEach(checks) { payment in
                        let name = names.name(payment.payerId)
                        Button { sheet = .payment(payment) } label: {
                            MemberPaymentRow(name: name, avatarName: name, mark: .check, spoken: "To check", arrow: .shown)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the payment")
                    }
                    ForEach(items, id: \.share.id) { row($0.share, $0.mark, opens: opens) }
                }
                .benahCard()
            }
        }
    }

    @ViewBuilder private func row(_ share: JamiyaShare, _ mark: MemberPaymentMark, opens: Bool) -> some View {
        let line = ShareLine(share, in: jamiya, me: myId, isPast: true, name: names.name)
        let action = action(share)
        // The amount is the same for everyone and on the card.
        let detail = line.detail == jamiya.monthlyContribution.formatted() || line.detail == mark.note ? nil : line.detail
        let row = MemberPaymentRow(name: names.you(share.memberId, me: myId), avatarName: names.name(share.memberId), mark: mark,
                                   spoken: "\(line.spoken ?? line.badge), \(line.detail)", detail: detail,
                                   arrow: action != nil ? .shown : opens ? .space : .none)
        if let action {
            Button { open(action, share) } label: { row }.buttonStyle(.plain).accessibilityHint(hint(action))
        } else {
            row
        }
    }

    private func hint(_ action: JamiyaShare.Action) -> String {
        switch action {
        case .payment: "Opens the payment"
        case .debt: "Opens this debt"
        case .cover: "Opens covering this payment"
        case .receive: "Opens this payment, to say you got it in cash"
        }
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

/// The small arrow at the end of a row that opens something.
struct RowArrow: View {
    var body: some View {
        BenahIconView(.chevron, size: 13).foregroundStyle(Color.benah.textTertiary).accessibilityHidden(true)
    }
}

/// A round in a list: who received it, "Round 2 · Jan 2027", and a mark. Words only for what is still open.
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
        let badge = badge, name = receiver.map { MemberNames.shared.name($0) } ?? "–"
        let isSettled = badge.tone == .success
        Button(action: open) {
            MarkRow(name: receiver == myId ? "You" : name, avatarName: name, detail: jamiya.roundText(round),
                    note: isSettled ? nil : badge.text, noteColor: badge.tone == .danger ? Color.benah.danger : Color.benah.textSecondary,
                    mark: mark(badge.tone), arrow: opens ? .shown : .space, spoken: "")
        }
        .buttonStyle(.plain)
        .allowsHitTesting(opens)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(jamiya.roundText(round)), to \(receiver == myId ? "you" : name), \(badge.text)")
        .accessibilityAddTraits(opens ? .isButton : [])
        .accessibilityHint(opens ? "Opens this round" : "")
    }

    private func mark(_ tone: BadgeTone) -> RoundMark {
        let yellow = MemberPaymentMark.check
        switch tone {
        case .success: return RoundMark(icon: .check, fill: Color.benah.success, sign: Color.benah.bgSurface)
        case .danger: return RoundMark(fill: Color.benah.danger, sign: Color.benah.bgSurface)
        // Sent, or waiting for an answer.
        default: return RoundMark(icon: badge.text.hasSuffix("unpaid") ? nil : .clock, fill: yellow.fill, sign: yellow.sign)
        }
    }
}
