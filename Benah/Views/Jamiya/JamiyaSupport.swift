// JamiyaSupport.swift
// Small helpers and pieces of UI shared by the Jam'iya screens.

import SwiftUI
import Observation

// MARK: - Rules

/// The limits for a Jam'iya, in one place so they're easy to change.
enum JamiyaRules {
    /// With 2 people a Jam'iya isn't needed: they can just pay each other.
    static let minMembers = 3
    /// One turn per month, so 24 members = 2 years.
    static let maxMembers = 24
    static let minMonthly = Money(dinars: 10)
    static let maxMonthly = Money(dinars: 10_000)
    static let descriptionLimit = 120
    static let nameLimit = 40

    /// What each member pays a month so that everyone's turn pays out at least `payout`.
    /// Rounded up to a whole fils when it doesn't divide evenly: 1,000 for 3 members = 333.334.
    static func monthly(forPayout payout: Money, members: Int) -> Money {
        guard members > 0 else { return .zero }
        return Money(fils: (payout.fils + members - 1) / members)
    }
}

// MARK: - Jamiya helpers

// Dates, deadlines and "starts in…" live in Models/JamiyaSchedule.swift (Bahrain time).
extension Jamiya {
    /// Members who actually joined (not just invited).
    var joinedIds: [String] { memberIds.filter { !invited.contains($0) } }
    var openPlaces: Int { max(0, memberCount - memberIds.count) }
    var allRounds: [Int] { Array(1...max(memberCount, 1)) }
    /// Smallest size the host can change it to before the start: everyone already in it, and never under 3.
    /// Turns above the new size are cleared, so those members pick again.
    var minimumMemberCount: Int { max(JamiyaRules.minMembers, memberIds.count) }
    /// Members whose chosen turn wouldn't exist with `size` places.
    func turnsLost(ifSize size: Int) -> [String] { turns.filter { $0.value > size }.map(\.key) }
    var freeTurns: [Int] { allRounds.filter { recipient(ofRound: $0) == nil } }
    var chosenTurnCount: Int { allRounds.count - freeTurns.count }

    var isReadyToStart: Bool {
        status == .waiting && memberIds.count >= memberCount && invited.isEmpty && freeTurns.isEmpty
    }

    func isHost(_ userId: String?) -> Bool { userId == hostId }
    func shortMonth(ofRound round: Int) -> String { date(ofRound: round).formatted(Date.FormatStyle.dateTime.month(.abbreviated).year().inBahrain) }
    func longMonth(ofRound round: Int) -> String { date(ofRound: round).formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain) }
    /// "Round 3 · Feb 2027"
    func roundText(_ round: Int) -> String { "Round \(round) · \(shortMonth(ofRound: round))" }

    /// "Round 3 (Mar 2027)", inside a sentence.
    func roundInText(_ round: Int) -> String { "round \(round) (\(shortMonth(ofRound: round)))" }

    /// What accepting a swap changes for me. `chooses`: the person who asked, when they still
    /// pick one of the members who accept.
    func swapChange(from mine: Int, to theirs: Int, chooses asker: String? = nil) -> String {
        "\(asker.map { "If \($0) picks you, you'll" } ?? "You'll") get \(roundInText(theirs)) instead of \(roundInText(mine))."
    }

    /// The line under the name on a Jam'iya card.
    func cardDetail(for myId: String?) -> String {
        if let myId, invited.contains(myId) { return "" }
        switch status {
        case .waiting:
            return "\(joinedIds.count) of \(memberCount) joined"
        case .active:
            // The round lived in the removed status badge, so it leads this line now.
            let now = hasNotStartedYet ? startsInText : "Round \(currentRound) of \(memberCount)"
            if let myId, !paymentsToAnswer(by: myId).isEmpty { return "\(now) · A payment to check" }
            if let myId, hasDebt(myId) { return "\(now) · You owe money" }
            if let myId, isLate(myId) { return "\(now) · Your payment is late" }
            if let myId, needsToPay(myId) { return "\(now) · You still need to pay" }
            if let myId, let mine = turns[myId] {
                // Already over. "You received" only when all of it really reached me.
                if mine < currentRound {
                    let shares = ledger().shares(inRound: mine)
                    let gotAll = !shares.isEmpty && shares.allSatisfy(\.reachedReceiver)
                    return "\(now) · \(gotAll ? "You received" : "Your turn was") round \(mine)"
                }
                // My round is this one: the line already names it.
                return mine == currentRound && !hasNotStartedYet ? "\(now) · Your turn"
                    : "\(now) · Your turn: round \(mine), \(shortMonth(ofRound: mine))"
            }
            return "\(now) · \(roundProgress.done) of \(roundProgress.total) paid"
        case .completed:
            if let myId, hasDebt(myId) { return "Completed · you still owe money" }
            return "All \(memberCount) rounds done"
        }
    }

    /// A turn can be swapped until its payout has happened.
    func canSwap(round: Int) -> Bool {
        status == .completed ? false : (status == .waiting || round > currentRound)
    }

    /// Members a group request goes to: everyone with a later (or earlier) turn that can still swap.
    func swapCandidates(for userId: String, later: Bool) -> [String] {
        guard let mine = turns[userId] else { return [] }
        return turns.filter { uid, round in
            // Moving me later moves them earlier, which nobody with a debt can do.
            uid != userId && canSwap(round: round) && (later ? round > mine && !hasDebt(uid) : round < mine)
        }
        .sorted { $0.value < $1.value }
        .map(\.key)
    }
}

extension Date {
    /// "Thu, 10 Dec 2026" style date used across the Jam'iya screens.
    var benahDay: String { formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().inBahrain) }
    /// "Thu 5 Mar" in Bahrain time.
    /// "26 Dec"
    var benahDayMonth: String { formatted(Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain) }
    var benahShortDay: String { formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).inBahrain) }
}

extension Money {
    /// Reads what someone typed, e.g. "50", "50.5" or "50.000". Max 3 decimals, must be more than 0.
    static func parse(_ text: String) -> Money? {
        let cleaned = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])), whole >= 0 else { return nil }
        var fils = whole * 1000
        if parts.count == 2 {
            let decimals = String(parts[1])
            guard decimals.count <= 3, decimals.allSatisfy(\.isNumber) else { return nil }
            fils += Int(decimals.padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
        }
        return fils > 0 ? Money(fils: fils) : nil
    }

    /// "50.000" (no currency), for putting back into a Jam'iya text field.
    var jamiyaFieldText: String { "\(fils / 1000).\(String(format: "%03ld", fils % 1000))" }
}

// MARK: - Member names

/// Remembers members' names so every screen doesn't load them again.
@Observable
@MainActor
final class MemberNames {
    static let shared = MemberNames()

    private(set) var names: [String: String] = [:]
    /// Phone numbers, shown under names in Your lists ("" when someone signed up by email).
    private(set) var phones: [String: String] = [:]
    private var loading: Set<String> = []

    func name(_ id: String) -> String { names[id] ?? "Member" }
    /// "+973 3333 4444", or nil when there's no number.
    func phone(_ id: String) -> String? {
        guard let number = phones[id], !number.isEmpty else { return nil }
        return PhoneFormat.display(number)
    }
    /// Shown for someone who deleted their account.
    static let deleted = "Deleted member"

    func firstName(_ id: String) -> String {
        name(id) == Self.deleted ? Self.deleted : (name(id).split(separator: " ").first.map(String.init) ?? "Member")
    }

    /// In lists of payments: just "You" for me, so it never wraps.
    func you(_ id: String, me: String?) -> String { id == me ? "You" : name(id) }

    /// The first name, or the full name when someone else in `people` shares it.
    func shortName(_ id: String, among people: [String]) -> String {
        people.contains { $0 != id && firstName($0) == firstName(id) } ? name(id) : firstName(id)
    }

    /// Two people in one sentence: first names, or full names when the first names are the same.
    func pair(_ a: String, _ b: String) -> (String, String) {
        firstName(a) == firstName(b) ? (name(a), name(b)) : (firstName(a), firstName(b))
    }

    /// "<full name> (You)" for me, the name for everyone else.
    func display(_ id: String, me: String?) -> String { id == me ? "\(name(id)) (You)" : name(id) }

    func load(_ ids: [String], from store: DataStore) async {
        for id in ids where (names[id] == nil || phones[id] == nil) && !loading.contains(id) {
            loading.insert(id)
            do {
                if let user = try await store.get(AppUser.self, at: FirestorePath.user(id)) {
                    names[id] = user.fullName
                    phones[id] = user.phone
                } else {
                    // The profile is gone: that person deleted their account.
                    names[id] = Self.deleted
                    phones[id] = ""
                }
            } catch {
                // Offline or refused: no name for now, tried again next time.
            }
            loading.remove(id)
        }
    }

    /// "A and B", "A, B and C"
    func list(_ ids: [String], firstNamesOnly: Bool = false) -> String {
        let all = ids.map { firstNamesOnly ? firstName($0) : name($0) }
        guard all.count > 1, let last = all.last else { return all.first ?? "" }
        return all.dropLast().joined(separator: ", ") + " and " + last
    }
}

// MARK: - Shared UI

struct JamiyaIconTile: View {
    var size: CGFloat = 44

    var body: some View {
        BenahIconView(.jamiya, size: size * 0.55)
            .foregroundStyle(Color.benah.jamiya)
            .frame(width: size, height: size)
            .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = Color.benah.textPrimary
    /// A payment method's icon before the value.
    var method: JamiyaPayment.Method? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s12)
            HStack(spacing: 6) {
                if let method { PaymentMethodIcon(method: method.record, style: .inline) }
                Text(value)
                    .benahFont(.bodyMStrong)
                    .multilineTextAlignment(.trailing)
            }
            .foregroundStyle(valueColor)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The bar pinned to the bottom of a screen with its main button(s).
struct BottomActionBar<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: Space.s8) { content }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s8)
            .frame(maxWidth: .infinity)
            .background {
                Color.benah.bgCanvas
                    .overlay(alignment: .top) { Divider() }
                    .ignoresSafeArea()
            }
    }
}

/// Big screen title with an optional badge on the right, e.g. "Family Circle   • Active".
struct JamiyaTitle: View {
    let title: String
    var subtitle: String? = nil
    /// Under the title, and only when it says something the page doesn't show already.
    var badge: String? = nil
    var badgeTone: BadgeTone = .neutral
    /// For VoiceOver, when there is no badge.
    var spokenState: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(spokenState ?? "")
            if let subtitle {
                Text(subtitle)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if let badge { StatusBadge(badge, tone: badgeTone).lineLimit(1).fixedSize() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// At least 44 × 44, around the middle of whatever it's put on.
private struct LargeTapArea: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: min(0, (rect.width - 44) / 2), dy: min(0, (rect.height - 44) / 2)))
    }
}

extension View {
    /// Makes a small button easy to tap without making it look bigger or moving anything.
    /// Goes on the button's label, not on the button.
    func largeTapArea() -> some View { contentShape(LargeTapArea()) }
}

/// Coloured message card, e.g. "You've joined Office Circle".
struct NoticeCard: View {
    enum Tone { case success, info, warning, danger }
    let icon: BenahIcon
    let title: String
    var message: String? = nil
    var tone: Tone = .info

    private var colors: (fg: Color, bg: Color) {
        switch tone {
        case .success: (Color.benah.success, Color.benah.successTint)
        case .info: (Color.benah.info, Color.benah.infoTint)
        case .warning: (Color.benah.warning, Color.benah.warningTint)
        case .danger: (Color.benah.danger, Color.benah.dangerTint)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(icon, size: 20).foregroundStyle(colors.fg)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).benahFont(.bodyMStrong).foregroundStyle(colors.fg)
                if let message {
                    Text(message).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s16)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Multi-line text field in the Benah style (Description, Message to the group…).
struct BenahTextArea: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var isRequired: Bool = false
    var error: String? = nil
    var maxLength: Int? = nil
    /// Show the "0/40" letter counter under the field. The limit still applies when it's hidden.
    var showsCounter: Bool = true
    var singleLine: Bool = false

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(label).benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                if isRequired {
                    Text("*").benahFont(.labelM).foregroundStyle(Color.benah.danger).accessibilityHidden(true)
                }
            }
            TextField(placeholder, text: $text, axis: singleLine ? .horizontal : .vertical)
                .lineLimit(singleLine ? 1...1 : 3...6)
                .onChange(of: text) { _, newValue in
                    if let maxLength, newValue.count > maxLength { text = String(newValue.prefix(maxLength)) }
                }
                .benahFont(.bodyL)
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                .focused($isFocused)
                .padding(Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(error != nil ? Color.benah.danger : (isFocused ? Color.benah.brandNavy : Color.benah.borderStrong),
                                      lineWidth: error != nil ? 1.5 : (isFocused ? 2 : 1))
                }
            if error != nil || (maxLength != nil && showsCounter) {
                HStack(alignment: .top, spacing: 6) {
                    if let error {
                        BenahIconView(.alert, size: 14)
                        Text(error).benahFont(.caption)
                    }
                    Spacer(minLength: 0)
                    if let maxLength, showsCounter {
                        Text("\(text.count)/\(maxLength)")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textTertiary)
                    }
                }
                .foregroundStyle(Color.benah.danger)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Selectable row card with a radio button (used for turns and swap choices).
struct SelectableCard<Content: View>: View {
    let isSelected: Bool
    var isLocked: Bool = false
    let action: () -> Void
    let content: Content

    init(isSelected: Bool, isLocked: Bool = false, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.isSelected = isSelected
        self.isLocked = isLocked
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                content
                Spacer(minLength: Space.s8)
                if isLocked {
                    BenahIconView(.lock, size: 16).foregroundStyle(Color.benah.textTertiary)
                } else {
                    RadioView(isSelected: isSelected)
                }
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.benah.jamiyaTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.jamiyaSolid : Color.benah.borderDefault,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .opacity(isLocked ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// "Round 3" stacked label used in schedules.
struct RoundNumber: View {
    let round: Int
    var highlighted: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            Text("Round").benahFont(.labelS).foregroundStyle(Color.benah.textSecondary)
            Text("\(round)")
                .benahFont(.title2)
                .foregroundStyle(highlighted ? Color.benah.jamiya : Color.benah.textPrimary)
        }
        .frame(width: 52)
        .accessibilityElement(children: .combine)
    }
}

/// The payout order: who receives the pot in which month.
struct PayoutScheduleCard: View {
    let jamiya: Jamiya
    let myId: String?
    var title: String = "Payout schedule"
    var note: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text(title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                } else if let note {
                    Text(note).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            ForEach(jamiya.allRounds, id: \.self) { round in
                row(round)
            }
        }
        .benahCard()
    }

    private func row(_ round: Int) -> some View {
        let owner = jamiya.recipient(ofRound: round)
        let isMine = owner != nil && owner == myId
        let isCurrent = jamiya.status == .active && round == jamiya.currentRound
        let isDone = jamiya.status == .completed || (jamiya.status == .active && round < jamiya.currentRound)

        return HStack(spacing: Space.s12) {
            RoundNumber(round: round, highlighted: isMine)
            VStack(alignment: .leading, spacing: 2) {
                Text(owner.map { names.display($0, me: myId) } ?? "Free turn")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(owner == nil ? Color.benah.textTertiary : Color.benah.textPrimary)
                Text(jamiya.shortMonth(ofRound: round))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: 0)
            if isCurrent {
                HStack(spacing: 4) {
                    BenahIconView(.lock, size: 13)
                    Text("Current").benahFont(.captionStrong)
                }
                .lineLimit(1).fixedSize()
                .foregroundStyle(Color.benah.textSecondary)
            } else if isDone {
                StatusBadge("Paid out", tone: .success).lineLimit(1).fixedSize()
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, Space.s8)
        .background(isMine ? Color.benah.jamiyaTint : (isCurrent ? Color.benah.bgSunken : Color.clear),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Person row: avatar, name, a line under it, and an optional badge.
/// The name is never cut: it wraps, and the badge keeps its full size.
struct MemberRow: View {
    let name: String
    let detail: String
    var badge: String? = nil
    var badgeTone: BadgeTone = .neutral
    /// What VoiceOver says for the badge, when the written one is short ("Owes" → "Owes you").
    var badgeSpoken: String? = nil
    /// Whose initials the circle shows when `name` is "You".
    var avatarName: String? = nil
    /// Host only, for an invited member who hasn't answered: a small bell to remind them.
    var onRemind: (() -> Void)? = nil
    /// A small icon before `detail`, only when both fit on one line.
    var detailMethod: JamiyaPayment.Method? = nil

    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private var detailLine: some View {
        if let detailMethod {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) {
                    PaymentMethodIcon(method: detailMethod.record, style: .inline)
                    Text(detail).lineLimit(1)
                }
                Text(detail)
            }
        } else {
            Text(detail)
        }
    }

    /// A long badge ("Owes Abdulrahman") or very large text would squeeze the name: the badge goes under it.
    private var badgeBelow: Bool { typeSize.isAccessibilitySize || (badge?.count ?? 0) > 12 }

    @ViewBuilder private var badgeView: some View {
        if let badge {
            StatusBadge(badge, tone: badgeTone).lineLimit(1).fixedSize()
                .accessibilityLabel(badgeSpoken ?? badge)
        }
    }

    var body: some View {
        HStack(spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                AvatarView(initials: (avatarName ?? name).initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    if !detail.isEmpty {
                        detailLine.benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    if badgeBelow { badgeView.padding(.top, 2) }
                }
                .multilineTextAlignment(.leading) // also inside a Button, which centres wrapped text
                Spacer(minLength: 0) // the 12 pt on each side is enough room
                if !badgeBelow { badgeView }
            }
            .accessibilityElement(children: .combine)
            if let onRemind {
                Button(action: onRemind) {
                    BenahIconView(.bell, size: 16)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(width: 32, height: 32)
                        .background(Color.benah.brandNavyTint, in: Circle())
                        .frame(width: 44, height: 44) // comfortable tap area
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remind \(name)")
                .padding(.leading, -Space.s8)
            }
        }
    }
}

// MARK: - Swipe actions (rows inside cards, where List's .swipeActions isn't available)

struct SwipeAction: Identifiable {
    let id = UUID()
    let title: String
    let icon: BenahIcon
    let tint: Color
    let action: () -> Void
}

/// Swipe a row left to reveal round buttons (like Messages), or full-height square ones
/// (`.square`, like a list's swipe actions). With no actions it's a plain row.
/// VoiceOver users get the same actions from the rotor.
struct SwipeActionsRow<Content: View>: View {
    enum Style { case circle, square }

    let actions: [SwipeAction]
    var style: Style = .circle
    /// Tapping the closed row. Used instead of a Button inside it, which would also fire on a swipe.
    var onTap: (() -> Void)? = nil
    let content: Content

    @State private var offset: CGFloat = 0
    @State private var startOffset: CGFloat = 0
    private let circle: CGFloat = 44
    private let gap: CGFloat = Space.s12

    private let squareWidth: CGFloat = 80

    init(actions: [SwipeAction], style: Style = .circle, onTap: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.actions = actions
        self.style = style
        self.onTap = onTap
        self.content = content()
    }

    private var openWidth: CGFloat {
        style == .square ? squareWidth * CGFloat(actions.count)
                         : (circle + gap) * CGFloat(actions.count) + gap
    }
    /// 0 when closed, 1 when fully open: the circles grow in as the row slides.
    private var reveal: CGFloat { min(1, max(0, -offset / openWidth)) }

    var body: some View {
        if actions.isEmpty {
            content
        } else if style == .square {
            slidingContent
                .frame(maxWidth: .infinity)
                // Behind the row and exactly as tall as it: the square buttons.
                .background(alignment: .trailing) {
                    HStack(spacing: 0) {
                        ForEach(actions) { item in
                            Button {
                                close()
                                item.action()
                            } label: {
                                VStack(spacing: Space.s4) {
                                    BenahIconView(item.icon, size: 20)
                                    Text(item.title).benahFont(.labelM)
                                }
                                .foregroundStyle(Color.white)
                                .frame(width: squareWidth)
                                .frame(maxHeight: .infinity)
                                .background(item.tint)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                        }
                    }
                    .opacity(offset < 0 ? 1 : 0)
                    .allowsHitTesting(offset < 0)
                }
                .clipped()
                .accessibilityActions {
                    ForEach(actions) { item in
                        Button(item.title, action: item.action)
                    }
                }
        } else {
            ZStack(alignment: .trailing) {
                HStack(spacing: gap) {
                    ForEach(actions) { item in
                        Button {
                            close()
                            item.action()
                        } label: {
                            BenahIconView(item.icon, size: 18)
                                .foregroundStyle(Color.white)
                                .frame(width: circle, height: circle)
                                .background(item.tint, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                    }
                }
                .padding(.trailing, gap / 2)
                .scaleEffect(0.6 + 0.4 * reveal)
                .opacity(reveal)
                .allowsHitTesting(offset < 0)

                content
                    .background(Color.benah.bgSurface)
                    .offset(x: offset)
                    .gesture(
                        DragGesture(minimumDistance: 15)
                            .onChanged { value in
                                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                offset = min(0, max(-openWidth - 30, startOffset + value.translation.width))
                            }
                            .onEnded { value in
                                let shouldOpen = startOffset + value.translation.width < -openWidth / 2
                                withAnimation(.snappy) { offset = shouldOpen ? -openWidth : 0 }
                                startOffset = offset
                            }
                    )
                    .onTapGesture { if offset != 0 { close() } else { onTap?() } }
            }
            .clipped()
            .accessibilityActions {
                ForEach(actions) { item in
                    Button(item.title, action: item.action)
                }
            }
        }
    }

    /// The row itself, sliding left with the finger (square style).
    private var slidingContent: some View {
        content
            .background(Color.benah.bgSurface)
            .offset(x: offset)
            .gesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        offset = min(0, max(-openWidth - 30, startOffset + value.translation.width))
                    }
                    .onEnded { value in
                        let shouldOpen = startOffset + value.translation.width < -openWidth / 2
                        withAnimation(.snappy) { offset = shouldOpen ? -openWidth : 0 }
                        startOffset = offset
                    }
            )
            .onTapGesture { if offset != 0 { close() } else { onTap?() } }
    }

    private func close() {
        withAnimation(.snappy) { offset = 0 }
        startOffset = 0
    }
}
