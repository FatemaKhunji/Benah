// JamiyaCards.swift
// The "bank cards" of the Jam'iya tab, and the small pieces the screen inside a
// Jam'iya shares with them: pills, the amount, the collection bar, round shortcuts, and a
// member with a tick, a clock or a red mark.

import SwiftUI

// MARK: - Colours

/// Soft lavender cards with dark text in light mode, dark plum ones with white text in dark mode.
enum JamiyaCardColor {
    static let front  = Color(lightHex: 0xA99ABD, darkHex: 0x43344E)
    static let middle = Color(lightHex: 0xC3B5D6, darkHex: 0x352A3D)
    static let back   = Color(lightHex: 0xDDD2EB, darkHex: 0x2A2230)
    static let bar    = Color(lightHex: 0x4A1F73, darkHex: 0xE6D5F2)
    static let text   = Color(lightHex: 0x2A1B38, darkHex: 0xFFFFFF)
    static let muted  = Color(lightHex: 0x2A1B38, darkHex: 0xFFFFFF, lightAlpha: 0.88, darkAlpha: 0.72)
    static let soft   = Color(lightHex: 0x2A1B38, darkHex: 0xFFFFFF, lightAlpha: 0.14, darkAlpha: 0.11)
    static let host     = Color(lightHex: 0x4A1F73, darkHex: 0xCDB4E6)
    /// A status that asks nothing of me.
    static let status = Color(lightHex: 0x2A1B38, darkHex: 0xFFFFFF, lightAlpha: 0.88, darkAlpha: 0.75)
    static let dueText = Color(lightHex: 0x3B2600, darkHex: 0xFFD98A)
    static let dueFill = Color(lightHex: 0xF5BE4F, darkHex: 0xF5B83D, lightAlpha: 1, darkAlpha: 0.2)
    static let urgentText = Color(lightHex: 0xFFFFFF, darkHex: 0xFFB3AD)
    static let urgentFill = Color(lightHex: 0xB3261E, darkHex: 0xFF453A, lightAlpha: 1, darkAlpha: 0.22)

    /// Around each card: a soft purple in light mode, so there's no grey smudge on the light cards.
    static let shadow = Color(lightHex: 0x2A1B38, darkHex: 0x000000, lightAlpha: 0.12, darkAlpha: 0.3)

    /// Light mode: the front card is the darkest and the ones behind get lighter. Dark mode: the
    /// front card is the lightest and the ones behind get darker.
    static func shade(_ depth: Int) -> Color { depth == 0 ? front : depth == 1 ? middle : back }
}

// MARK: - What a card says

extension Money {
    /// "BHD 250", or "BHD 33.334" when the fils matter.
    var short: String { fils % 1000 == 0 ? String(formatted().dropLast(4)) : formatted() }
    /// The same without the currency: "250".
    var shortNumber: String { short.replacingOccurrences(of: "BHD ", with: "") }
}

extension Jamiya {
    struct CardStatus: Equatable {
        /// Red and yellow are tags, only for what I have to do. The rest is plain text.
        enum Tone { case plain, yellow, red }
        let text: String
        var tone = Tone.plain
    }

    /// The one status on a card: what I have to do, or else where the Jam'iya is.
    func cardStatus(for myId: String, swaps: [SwapRequest] = [], now: Date = .now) -> CardStatus {
        if let action = myAction(myId, swaps: swaps, now: now) { return action.tag }
        switch status {
        case .waiting:
            return CardStatus(text: cardStage(now: now))
        case .active where hasNotStartedYet(now: now):
            return CardStatus(text: cardStage(now: now))
        case .active, .completed:
            let owedToMe = ledger(now: now).debts(owedTo: myId).count
            if owedToMe > 0 { return CardStatus(text: "Owed \((monthlyContribution * owedToMe).short)") }
            let waits = status == .completed && (payments ?? [:]).values.contains { $0.status == .sent }
            return CardStatus(text: waits ? "Not confirmed" : cardStage(now: now))
        }
    }

    /// Where it is, whatever I have to do: "2 of 5 joined", "Round 1 of 5", "Completed".
    func cardStage(now: Date = .now) -> String {
        switch status {
        case .waiting: "\(joinedIds.count) of \(memberCount) joined"
        case .active: hasNotStartedYet(now: now) ? startsInText(now: now) : "Round \(currentRound) of \(memberCount)"
        case .completed: "Completed"
        }
    }

    /// "Your turn: Jan" on the front card. Nil in my own round: the card already says "to you".
    func cardTurn(for myId: String) -> String? {
        guard let mine = turns[myId] else { return nil }
        if status == .active {
            if mine == currentRound { return nil }
            if mine < currentRound {
                let shares = ledger().shares(inRound: mine)
                return !shares.isEmpty && shares.allSatisfy(\.reachedReceiver) ? "You received" : "Your turn was round \(mine)"
            }
        }
        // The year only when the month alone could mean two dates.
        let isFar = mine - max(currentRound, 1) > 11
        let month = isFar ? shortMonth(ofRound: mine)
            : date(ofRound: mine).formatted(Date.FormatStyle.dateTime.month(.abbreviated).inBahrain)
        return "Your turn: \(month)"
    }
}

extension Jamiya {
    /// "Nov 2026": the month of the last round.
    var endMonth: String { shortMonth(ofRound: memberCount) }

    /// "Jul – Nov", or "Nov 2026 – Feb 2027" when the years differ.
    var monthsItRan: String {
        let first = date(ofRound: 1), last = date(ofRound: memberCount)
        guard BenahTime.calendar.component(.year, from: first) == BenahTime.calendar.component(.year, from: last) else {
            return "\(shortMonth(ofRound: 1)) – \(endMonth)"
        }
        let month = Date.FormatStyle.dateTime.month(.abbreviated).inBahrain
        return "\(first.formatted(month)) – \(last.formatted(month))"
    }
}

extension Jamiya.MyAction {
    /// The tag at the top of the card.
    var tag: Jamiya.CardStatus {
        switch self {
        case .owe(let money): .init(text: "Owe \(money.short)", tone: .red)
        case .late: .init(text: "Late", tone: .red)
        case .pay(let money): .init(text: "Pay \(money.short)", tone: .yellow)
        case .check: .init(text: "To check", tone: .yellow)
        case .chooseTurn: .init(text: "Choose turn", tone: .yellow)
        case .swap: .init(text: "Swap request", tone: .yellow)
        }
    }

    /// The line at the bottom of the front card.
    var line: String {
        switch self {
        case .owe(let money): "You owe \(money.short)"
        case .late: "You're late"
        case .pay(let money): "Pay \(money.short)"
        case .check(let count): "\(count) payment\(count == 1 ? "" : "s") to check"
        case .chooseTurn: "Choose your turn"
        case .swap: "Swap request"
        }
    }
}

// MARK: - Small pieces

/// A pill on a card.
struct CardPillView: View {
    let text: String
    var icon: BenahIcon? = nil
    var isUrgent = false

    var body: some View {
        HStack(spacing: 6) {
            if let icon { BenahIconView(icon, size: 15) }
            Text(text).benahFont(.captionStrong).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(isUrgent ? JamiyaCardColor.urgentText : JamiyaCardColor.text)
        .padding(.horizontal, Space.s12)
        .frame(minHeight: 32)
        .background(isUrgent ? JamiyaCardColor.urgentFill : JamiyaCardColor.soft, in: Capsule())
    }
}

/// The status of a card in the stack: a red or yellow tag, or plain text.
struct CardStatusView: View {
    let status: Jamiya.CardStatus

    var body: some View {
        let text = Text(status.text).benahFont(.captionStrong).lineLimit(1).minimumScaleFactor(0.8)
        switch status.tone {
        case .plain: text.foregroundStyle(JamiyaCardColor.status)
        case .yellow: tag(text, JamiyaCardColor.dueText, JamiyaCardColor.dueFill)
        case .red: tag(text, JamiyaCardColor.urgentText, JamiyaCardColor.urgentFill)
        }
    }

    private func tag(_ text: some View, _ color: Color, _ fill: Color) -> some View {
        text.foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(fill, in: Capsule())
    }
}

/// A Jam'iya's whole name, with the host mark right after it: a little smaller when it's long, then on
/// two lines. Never cut off.
struct JamiyaNameLabel: View {
    let name: String
    let isHost: Bool
    var color = JamiyaCardColor.text
    var isCentered = false
    /// No room for a second line: a long name gets smaller, then ends in "…".
    var isOneLine = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(.title3).fixedSize()
            line(.button).fixedSize()
            if isOneLine {
                line(.button)
            } else {
                // The space doesn't break, so the mark stays with the last word.
                (Text(name) + (isHost ? Text("\u{00A0}") + HostMark.text : Text("")))
                    .benahFont(.button)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(color)
        .multilineTextAlignment(isCentered ? .center : .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isHost ? "\(name), You're the host" : name)
    }

    private func line(_ font: BenahTextStyle) -> some View {
        HStack(spacing: 6) {
            Text(name).benahFont(font).lineLimit(1).minimumScaleFactor(0.8)
            if isHost { HostMark() }
        }
    }
}

/// "BHD 250", with a small BHD.
struct CardAmount: View {
    let money: Money

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("BHD").benahFont(.bodyMStrong).foregroundStyle(JamiyaCardColor.muted)
            Text(money.shortNumber).benahFont(.amountXL).foregroundStyle(JamiyaCardColor.text)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(money.formatted())
    }
}

/// Next to the name of a Jam'iya I host: a person with a small star, always purple.
struct HostMark: View {
    /// Inside a name on two lines.
    static var text: Text {
        // Smaller, so the second line isn't taller than the first.
        let side: CGFloat = 17
        let small = Image(size: CGSize(width: side, height: side)) { context in
            context.draw(Image("HostMark"), in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return Text(small.renderingMode(.template)).foregroundStyle(JamiyaCardColor.host).baselineOffset(-3)
    }

    var body: some View {
        Image("HostMark")
            .foregroundStyle(JamiyaCardColor.host)
            .accessibilityLabel("You're the host")
    }
}

/// The name in the bar of an open Jam'iya, so its card starts at the top.
struct JamiyaBarTitle: ToolbarContent {
    let jamiya: Jamiya
    let myId: String?

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            JamiyaNameLabel(name: jamiya.name, isHost: jamiya.isHost(myId), color: Color.benah.textPrimary, isCentered: true)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// How much is collected (or how many joined), with one text at each end below it.
struct CardProgress: View {
    let done: Int
    let total: Int
    let left: String
    var right: String? = nil
    /// The right text says what I have to do.
    var isAction = false

    private var part: CGFloat { total > 0 ? min(1, CGFloat(done) / CGFloat(total)) : 0 }

    var body: some View {
        VStack(spacing: Space.s8) {
            GeometryReader { geo in
                Capsule().fill(JamiyaCardColor.soft)
                    .overlay(alignment: .leading) {
                        Capsule().fill(JamiyaCardColor.bar).frame(width: geo.size.width * part)
                    }
            }
            .frame(height: 6)
            .animation(.snappy, value: done)
            .accessibilityHidden(true)
            HStack {
                Text(left)
                Spacer(minLength: Space.s8)
                if let right {
                    Text(right)
                        .foregroundStyle(isAction ? JamiyaCardColor.dueText : JamiyaCardColor.text)
                        .multilineTextAlignment(.trailing)
                }
            }
            .benahFont(.captionStrong)
            .foregroundStyle(JamiyaCardColor.text)
        }
    }
}

/// Turns & swaps, in the bar next to the menu. The dot: a swap request waits for me.
struct JamiyaTurnsButton: View {
    let hasSwap: Bool
    let hint: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            BenahIconView(.swap, size: 18)
                .overlay(alignment: .topTrailing) {
                    if hasSwap { Circle().fill(Color.benah.danger).frame(width: 9, height: 9).offset(x: 5, y: -4) }
                }
        }
        .accessibilityLabel("Turns")
        .accessibilityHint(hasSwap ? "A swap request waits for you" : hint)
    }
}

// MARK: - One card

/// What every card shows: a row at the top, the pot, one line about it, and the bar.
/// The cards on the tab and the one inside a Jam'iya are the same size, so one can turn into the other.
struct JamiyaCardFace<Top: View>: View {
    let amount: Money
    let caption: String
    let progress: CardProgress
    @ViewBuilder let top: Top

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            top.frame(minHeight: 32)
            VStack(alignment: .leading, spacing: 2) {
                CardAmount(money: amount)
                Text(caption)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(JamiyaCardColor.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            progress
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The colour behind a card.
struct JamiyaCardBack: View {
    var depth = 0
    /// 1: the colour and flat edge of the card inside a Jam'iya, whatever its place in the stack was.
    var opened: CGFloat = 0
    static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    @Environment(\.colorScheme) private var colorScheme
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Self.shape.fill(JamiyaCardColor.shade(depth))
            .overlay { Self.shape.fill(JamiyaCardColor.front).opacity(opened) }
            .shadow(color: JamiyaCardColor.shadow.opacity(1 - opened), radius: isDark ? 7 : 8, y: isDark ? -3 : -2)
            .overlay { Self.shape.strokeBorder(Color.white.opacity(0.05 * (1 - opened))) }
    }
}

/// A card in the stack: name, status and arrow at the top.
struct JamiyaStackCard: View {
    let jamiya: Jamiya
    let isFront: Bool
    let myId: String
    var swaps: [SwapRequest] = []
    /// Only a narrow strip shows.
    var isTight = false

    var body: some View {
        let real = jamiya.cardStatus(for: myId, swaps: swaps)
        // In front, "2 of 5 joined" is under the bar already.
        let status = isPutAway ? Jamiya.CardStatus(text: jamiya.endMonth)
            : isFront && jamiya.status == .waiting && real.tone == .plain ? Jamiya.CardStatus(text: "Waiting") : real
        JamiyaCardFace(amount: jamiya.payout, caption: caption, progress: progress) {
            HStack(spacing: Space.s8) {
                JamiyaNameLabel(name: jamiya.name, isHost: jamiya.isHost(myId), isOneLine: isTight)
                Spacer(minLength: 0)
                CardStatusView(status: status).layoutPriority(1)
                BenahIconView(.chevron, size: 13).foregroundStyle(JamiyaCardColor.muted)
            }
        }
    }

    /// Finished and settled: when it ran is all there is to say.
    private var isPutAway: Bool { jamiya.isPutAway(for: myId) }

    private var progress: CardProgress {
        let action = jamiya.myAction(myId, swaps: swaps)
        let right = action?.line ?? jamiya.cardTurn(for: myId), isAction = action != nil
        switch jamiya.status {
        case .waiting:
            return CardProgress(done: jamiya.joinedIds.count, total: jamiya.memberCount,
                                left: "\(jamiya.joinedIds.count) of \(jamiya.memberCount) joined", right: right, isAction: isAction)
        case .active:
            let (done, total) = jamiya.roundProgress
            return CardProgress(done: done, total: total,
                                left: "\(done) of \(total) \(jamiya.roundWord())", right: right, isAction: isAction)
        case .completed:
            return CardProgress(done: 1, total: 1, left: "All \(jamiya.memberCount) rounds done",
                                right: isPutAway ? jamiya.monthsItRan : action?.line, isAction: isAction)
        }
    }

    private var caption: String {
        let monthly = "\(jamiya.monthlyContribution.short) a month"
        switch jamiya.status {
        case .waiting:
            // "Starts 1 Jan", or what everyone pays while there is no date yet.
            guard let start = jamiya.startDate, jamiya.daysUntilStart() >= 0 else { return "per turn · \(monthly)" }
            return "per turn · Starts \(start.formatted(Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain))"
        case .active:
            guard let receiver = jamiya.recipient(ofRound: jamiya.currentRound) else { return monthly }
            return "to \(receiver == myId ? "you" : MemberNames.shared.name(receiver))"
        case .completed:
            return monthly
        }
    }
}

/// The card at the top of an open Jam'iya, whatever its stage. The same place and size for all of
/// them, so every card in the stack can turn into it.
struct JamiyaPageCard: View {
    let jamiya: Jamiya
    let myId: String?

    var body: some View {
        switch jamiya.status {
        case .waiting: waiting
        case .active: active
        case .completed: completed
        }
    }

    private func face(_ amount: Money, _ caption: String, _ progress: CardProgress,
                      _ left: CardPillView, _ right: CardPillView? = nil) -> some View {
        JamiyaCardFace(amount: amount, caption: caption, progress: progress) {
            HStack(spacing: Space.s8) {
                left
                Spacer(minLength: 0)
                right
            }
        }
    }

    private var waiting: some View {
        let joined = jamiya.joinedIds.count
        let start = jamiya.startDate != nil && jamiya.daysUntilStart() >= 0
            ? "Starts \(jamiya.firstPayoutDate.formatted(Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain))" : "Waiting to start"
        return face(jamiya.payout, "Payout per turn",
                    CardProgress(done: joined, total: jamiya.memberCount,
                                 left: jamiya.placesText,
                                 right: "\(jamiya.monthlyContribution.short) a month"),
                    CardPillView(text: start, icon: .calendar),
                    CardPillView(text: "\(joined) of \(jamiya.memberCount) joined"))
    }

    /// Which round, when, whose payout, and how much is collected.
    private var active: some View {
        let round = jamiya.currentRound
        let (done, total) = jamiya.roundProgress
        let receiver = jamiya.recipient(ofRound: round).map { MemberNames.shared.display($0, me: myId) } ?? "–"
        return face(jamiya.payout, "to \(receiver)",
                    CardProgress(done: done, total: total, left: "\(done) of \(total) \(jamiya.roundWord())",
                                 right: "\(jamiya.monthlyContribution.short) each"),
                    CardPillView(text: "Round \(round) of \(jamiya.memberCount)"),
                    CardPillView(text: jamiya.date(ofRound: round).benahShortDay, icon: .calendar))
    }

    @ViewBuilder private var completed: some View {
        let state = jamiya.finishedState(for: myId ?? "")
        let ledger = jamiya.ledger()
        let settled = CardProgress(done: ledger.shares.filter(\.isClosed).count, total: ledger.shares.count,
                                   left: "\(ledger.shares.filter(\.isClosed).count) of \(ledger.shares.count) payments settled")
        switch state {
        case .everyonePaid, .allSettled:
            face(jamiya.totalPaidOut(), "Total paid out",
                 CardProgress(done: 1, total: 1, left: state == .everyonePaid ? "Everyone is paid" : "All settled",
                              right: "\(jamiya.memberCount) rounds"),
                 CardPillView(text: "Completed"),
                 CardPillView(text: "\(jamiya.shortMonth(ofRound: 1)) – \(jamiya.shortMonth(ofRound: jamiya.memberCount))"))
        case .unanswered:
            face(jamiya.monthlyContribution * ledger.unanswered.count, "Waiting to be confirmed", settled,
                 CardPillView(text: "Payment not confirmed yet"))
        case .myMoneyOwed:
            let owed = [jamiya].moneyOwed(for: myId ?? "")
            let iOwe = !owed.iOwe.isEmpty
            face(iOwe ? owed.totalIOwe : owed.totalOwedToMe, iOwe ? "You owe" : "You're owed", settled,
                 CardPillView(text: "Money still owed", isUrgent: iOwe))
        case .owedBetweenOthers:
            face(jamiya.monthlyContribution * ledger.debtsToReceivers.count, "Owed between other members", settled,
                 CardPillView(text: "Money still owed"))
        }
    }
}

extension View {
    /// The card's colour, and where the wallet animation lands on it.
    func jamiyaPageCard(_ id: String) -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background { JamiyaCardBack(opened: 1) }
            .accessibilityElement(children: .combine)
            .walletPageCard(id)
    }
}

// MARK: - The stack on the Jam'iya tab

/// All my Jam'iyas like the cards in Apple Wallet: all the same size, the first one whole in
/// front, and of the others the top strip with the name and one pill. A tap opens the Jam'iya.
struct JamiyaCardStack: View {
    /// Most important first.
    let jamiyas: [Jamiya]
    let myId: String
    /// Swap requests, by Jam'iya.
    var swaps: [String: [SwapRequest]] = [:]
    let pull: JamiyaStackPull
    var onFrame: (Jamiya, CGRect) -> Void = { _, _ in }
    let open: (Jamiya) -> Void

    /// Many cards may lie closer together.
    var mayTighten = false

    /// How much of a card behind another one shows.
    @ScaledMetric(relativeTo: .body) private var fullStrip: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var leastStrip: CGFloat = 50
    /// From the seventh card on they move closer, down to a strip that still shows the whole name.
    private var strip: CGFloat {
        mayTighten ? max(leastStrip, fullStrip - CGFloat(max(0, jamiyas.count - 6)) * 4) : fullStrip
    }
    static func isTight(_ depth: Int, of count: Int) -> Bool { count > 6 && depth > 0 }

    var body: some View {
        StackedCards(strip: strip) {
            ForEach(Array(jamiyas.enumerated()).reversed(), id: \.element.id) { depth, jamiya in
                Button { open(jamiya) } label: {
                    JamiyaStackCard(jamiya: jamiya, isFront: depth == 0, myId: myId, swaps: swaps[jamiya.id] ?? [],
                                    isTight: mayTighten && Self.isTight(depth, of: jamiyas.count))
                        .background { JamiyaCardBack(depth: depth) }
                        .contentShape(JamiyaCardBack.shape)
                }
                .buttonStyle(.plain)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame(jamiya, $0) }
                .modifier(SpreadsWithPull(pull: pull, place: jamiyas.count - 1 - depth, count: jamiyas.count))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(jamiya.name), \(jamiya.isHost(myId) ? "You're the host, " : "")\(spoken(jamiya))")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens \(jamiya.name)")
                // VoiceOver reads the front card, the most important one, first.
                .accessibilitySortPriority(Double(jamiyas.count - depth))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func spoken(_ jamiya: Jamiya) -> String {
        let swaps = swaps[jamiya.id] ?? []
        if let action = jamiya.myAction(myId, swaps: swaps) { return "\(jamiya.cardStage()), \(action.line)" }
        if jamiya.isPutAway(for: myId) { return "Completed, \(jamiya.longMonth(ofRound: jamiya.memberCount))" }
        return jamiya.status == .completed ? jamiya.cardStatus(for: myId, swaps: swaps).text : jamiya.cardDetail(for: myId)
    }
}

/// How far the page is pulled down past its top. Its own object, so a pull redraws only the cards.
@Observable @MainActor
final class JamiyaStackPull {
    var distance: CGFloat = 0

    /// What to add to the page's own movement. As in Wallet, the card at the back (`place` 0) hardly
    /// moves, the front one goes furthest, and the strips between them grow evenly.
    func spread(place: Int, count: Int) -> CGFloat {
        guard count > 1 else { return 0 }
        let back: CGFloat = 0.2, front: CGFloat = 1.15
        return distance * (back + (front - back) * CGFloat(place) / CGFloat(count - 1) - 1)
    }
}

private struct SpreadsWithPull: ViewModifier {
    let pull: JamiyaStackPull
    let place: Int
    let count: Int

    func body(content: Content) -> some View { content.offset(y: pull.spread(place: place, count: count)) }
}

/// Every card as tall as the tallest one, each a strip lower than the one behind it.
private struct StackedCards: Layout {
    let strip: CGFloat

    private func cardHeight(_ width: CGFloat?, _ cards: Subviews) -> CGFloat {
        cards.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0,
               height: cardHeight(proposal.width, subviews) + strip * CGFloat(max(0, subviews.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = ProposedViewSize(width: bounds.width, height: cardHeight(bounds.width, subviews))
        for (place, card) in subviews.enumerated() {
            card.place(at: CGPoint(x: bounds.minX, y: bounds.minY + strip * CGFloat(place)), proposal: size)
        }
    }
}

// MARK: - Completed

/// The finished Jam'iyas with nothing left to do: one quiet row under the stack that opens their own screen.
/// (The Qattah tab uses the same row.)
struct CompletedJamiyasRow: View {
    let count: Int
    var hint = "Opens your completed Jam'iyas"
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s8) {
                Text("Completed").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text("\(count)").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                Spacer(minLength: 0)
                BenahIconView(.chevron, size: 13).foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.horizontal, Space.s20)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Completed, \(count)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(hint)
    }
}

// MARK: - Members inside a Jam'iya

/// Which of the three cards a member is in, and the mark at the end of their row.
struct MemberPaymentMark: Equatable {
    enum Section: CaseIterable { case problem, pending, settled }

    var section: Section
    var icon: BenahIcon?
    /// Only when the mark alone doesn't say enough: "3 days left", "To check".
    var note: String?

    init(_ share: JamiyaShare, toCheck: Bool = false) {
        guard share.coveredBy == nil else {
            (section, icon) = (.settled, .check)
            return
        }
        switch share.state {
        case .paid, .forgiven, .cancelled: (section, icon) = (.settled, .check)
        case .waiting: (section, icon, note) = (.pending, .clock, toCheck ? "To check" : nil)
        case .owed: section = .problem
        case .late(let days): (section, note) = (.problem, "\(days) day\(days == 1 ? "" : "s") left")
        case .unpaid: section = share.rejected == nil ? .pending : .problem
        }
    }

    /// A payment to check that has no row of its own.
    static let check: Self = {
        var mark = Self(JamiyaShare(round: 0, memberId: "", receiverId: "", creditorId: "", isDebt: false, state: .unpaid))
        (mark.icon, mark.note) = (.clock, "To check")
        return mark
    }()

    var color: Color {
        switch section {
        case .problem: Color.benah.danger
        case .pending: Color.benah.warning
        case .settled: Color.benah.success
        }
    }

    /// The round mark. The warning colour is brown in light mode (it's made for text), so this is yellow.
    var fill: Color { section == .pending ? Color(lightHex: 0xF2B456, darkHex: 0xFF9F0A) : color }
    var sign: Color { section == .pending ? Color(lightHex: 0x33210A, darkHex: 0x33210A) : Color.benah.bgSurface }
}

/// The round mark at the end of a row: a sign on a colour.
struct RoundMark: View {
    /// Nil: "!".
    var icon: BenahIcon?
    let fill: Color
    let sign: Color

    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 26

    var body: some View {
        Group {
            if let icon {
                BenahIconView(icon, size: size * 0.6)
            } else {
                Text("!").font(.custom("PlusJakartaSans-ExtraBold", fixedSize: size * 0.62))
            }
        }
        .foregroundStyle(sign)
        .frame(width: size, height: size)
        .background(fill, in: Circle())
    }
}

/// Picture, name, a short note and the round mark: members, and rounds that are over.
struct MarkRow: View {
    let name: String
    let avatarName: String
    /// A small line under the name.
    var detail: String? = nil
    var note: String? = nil
    var noteColor = Color.benah.textSecondary
    let mark: RoundMark
    /// The mark is only a colour and a sign, so VoiceOver says it in words.
    let spoken: String
    /// Another row on the page opens something: this one keeps the arrow's space, so the marks line up.
    var keepsArrowSpace = false
    /// What a tap opens, for VoiceOver.
    var hint = ""
    /// With this the row is a button with an arrow, without it neither: they can't disagree.
    var open: (() -> Void)? = nil

    var body: some View {
        if let open {
            Button(action: open) { row }
                .buttonStyle(.plain)
                .accessibilityHint(hint)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: avatarName.initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                if let detail { Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note).benahFont(.captionStrong).foregroundStyle(noteColor).lineLimit(1).fixedSize()
            }
            mark
            if open != nil || keepsArrowSpace { RowArrow().opacity(open == nil ? 0 : 1) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(spoken)")
    }
}

/// One member: picture, whole name, and the mark.
struct MemberPaymentRow: View {
    let name: String
    let avatarName: String
    let mark: MemberPaymentMark
    /// The mark is only a colour and a sign, so VoiceOver says it in words.
    let spoken: String
    var detail: String? = nil
    var keepsArrowSpace = false
    var hint = ""
    var open: (() -> Void)? = nil

    var body: some View {
        MarkRow(name: name, avatarName: avatarName, detail: detail, note: mark.note, noteColor: mark.color,
                mark: RoundMark(icon: mark.icon, fill: mark.fill, sign: mark.sign), spoken: spoken,
                keepsArrowSpace: keepsArrowSpace, hint: hint, open: open)
    }
}
