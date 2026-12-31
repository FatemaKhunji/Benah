// SwipeButtonsRow.swift
//
// A row that slides left to show round buttons with their names. The same everywhere in the app.
// Sliding never does anything: only a tap on a button does. Press and hold shows a menu with exactly
// the same actions, made from the same list.
//
// How to use it:
//   1. The page keeps the one open row:   @State private var openRow: String?
//   2. Each row:
//        SwipeButtonsRow(id: person.id, actions: [
//            SwipeButton(.remind, spoken: "Remind Sara Ali") { … },
//            SwipeButton(.remove, spoken: "Remove Sara Ali") { … },
//        ], openId: $openRow) { MyRow(person) }
//      With no actions it's just the row.
//   3. So that a tap elsewhere and scrolling close it: `.closesOpenRow($openRow)` on what is inside
//      the ScrollView, and `.closesOpenRowOnScroll($openRow)` on the ScrollView.
// A new kind of action goes in RowAction, so its name, symbol and colour are the same in every list.
//
// 📘 Learning note: the slide is UIKit's own pan recognizer. It can say no before it starts, so a
// vertical drag still scrolls and a drag to the right still slides the page back.

import SwiftUI

/// What can be done with someone in a list: one name, symbol and colour for the whole app.
enum RowAction {
    case remind, paidCash, cover, remove, delete, forgive

    var title: String {
        switch self {
        case .remind: "Remind"
        case .paidCash: "Paid cash"
        case .cover: "Cover"
        case .remove: "Remove"
        case .delete: "Delete"
        case .forgive: "Forgive"
        }
    }

    var symbol: String {
        switch self {
        case .remind: "bell"
        case .paidCash: "banknote"
        case .cover: "person.badge.plus"
        case .remove, .delete: "trash"
        case .forgive: "heart"
        }
    }

    var tint: Color {
        switch self {
        case .remind: Color.benah.actionNavy
        case .paidCash: Color.benah.actionGreen
        case .cover: Color.benah.actionTeal
        case .remove, .delete: Color.benah.actionRed
        case .forgive: Color.benah.bgSunken
        }
    }

    /// The colour of the symbol.
    var sign: Color { self == .forgive ? Color.benah.textPrimary : .white }
}

struct SwipeButton: Identifiable {
    let kind: RowAction
    let title: String
    let symbol: String
    /// The whole action, for VoiceOver.
    let spoken: String
    /// Grey, and does nothing.
    let isOn: Bool
    /// Why it can't be used yet, like "Pay your own share first": looks off, and a tap runs `run`, which
    /// says why. The menu has it as a second line.
    let blocked: String?
    let run: () -> Void
    var id: String { spoken }

    /// `title` and `symbol` only for another state of the same action, like "Reminded" with a tick.
    init(_ kind: RowAction, title: String? = nil, symbol: String? = nil, spoken: String,
         isOn: Bool = true, blocked: String? = nil, run: @escaping () -> Void) {
        self.kind = kind
        self.title = title ?? kind.title
        self.symbol = symbol ?? kind.symbol
        self.spoken = spoken
        self.isOn = isOn
        self.blocked = blocked
        self.run = run
    }
}

struct SwipeButtonsRow<Content: View>: View {
    let id: String
    let actions: [SwipeButton]
    /// The one open row of the page.
    @Binding var openId: String?
    /// Off where press and hold already does something else (Completed Qattahs: it picks several).
    var hasMenu = true
    @ViewBuilder let content: Content

    /// How far the finger moved, while it's down.
    @State private var drag: CGFloat?
    @ScaledMetric(relativeTo: .caption) private var scaledWidth: CGFloat = 68
    private let circle: CGFloat = 36
    private static var gap: CGFloat { Space.s4 }

    /// Three buttons still fit on the narrowest phone with very large text.
    private var buttonWidth: CGFloat { min(84, scaledWidth) }

    private var isOpen: Bool { openId == id }
    private var openWidth: CGFloat { (buttonWidth + Self.gap) * CGFloat(actions.count) + Space.s8 }
    private var offset: CGFloat {
        min(0, max(-openWidth - 24, (isOpen ? -openWidth : 0) + (drag ?? 0)))
    }

    /// How much of the buttons the row still covers.
    private var covered: CGFloat { max(0, openWidth - Space.s8 - Self.gap + offset) }

    var body: some View {
        if actions.isEmpty { content } else { slidingRow }
    }

    private var slidingRow: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: Self.gap) { ForEach(actions) { button($0) } }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // press and hold has the names in full size
                // Only the part the row has uncovered: the names reach above and below the row,
                // so they would show there while it's closed.
                .mask { Rectangle().offset(x: covered) }
                .padding(.vertical, -6) // the row doesn't get taller for the names
                .accessibilityHidden(!isOpen)
            content
                .contextMenu {
                    // (No buttons: no menu.)
                    ForEach(hasMenu ? actions : []) { item in
                        Button(role: item.kind == .remove || item.kind == .delete ? .destructive : nil, action: item.run) {
                            Label(item.title, systemImage: item.symbol)
                            if let blocked = item.blocked { Text(blocked) }
                        }
                        .disabled(!item.isOn || item.blocked != nil)
                        .needsConnection()
                    }
                }
                // No background: the card's shadow would draw a faint line around every row.
                .offset(x: offset)
                // Open: a tap closes it (see the page) and opens nothing.
                .allowsHitTesting(!isOpen)
                .accessibilityActions {
                    ForEach(actions.filter { $0.isOn && Connectivity.shared.isOnline }) { item in Button(item.spoken, action: item.run) }
                }
        }
        .contentShape(Rectangle())
        // Cut off at the sides only: the names reach a little above and below the row.
        .padding(.vertical, 6)
        // Closed, nothing is cut: a card's soft shadow would end in a square edge.
        .clipShape(Rectangle().inset(by: offset == 0 ? -Space.s32 : 0))
        .padding(.vertical, -6)
        .gesture(LeftSwipe(isOpen: isOpen, moved: { move($0) }, ended: { end($0, speed: $1) }))
    }

    private func button(_ item: SwipeButton) -> some View {
        Button {
            withAnimation(.snappy) { openId = nil }
            item.run()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: item.symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(item.isOn ? item.kind.sign : Color.benah.textSecondary)
                    .frame(width: circle, height: circle)
                    .background(item.isOn ? item.kind.tint : Color.benah.bgSunken, in: Circle())
                Text(item.title).benahFont(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 2)
                    .foregroundStyle(item.isOn ? Color.benah.textPrimary : Color.benah.textSecondary)
            }
            .opacity(item.blocked == nil ? 1 : 0.4)
            .frame(width: buttonWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!item.isOn)
        .needsConnection()
        .allowsHitTesting(isOpen)
        .accessibilityLabel(item.spoken)
    }

    private func move(_ distance: CGFloat) {
        if openId != nil && !isOpen { withAnimation(.snappy) { openId = nil } }
        drag = distance
    }

    private func end(_ distance: CGFloat, speed: CGFloat) {
        // Where it would come to rest decides.
        let end = (isOpen ? -openWidth : 0) + distance + speed * 0.15
        withAnimation(.snappy) {
            drag = nil
            if end < -openWidth / 2 { openId = id } else if isOpen { openId = nil }
        }
    }
}

extension View {
    /// On what is inside the ScrollView: a tap anywhere closes the open row, and still does what it does there.
    func closesOpenRow(_ openId: Binding<String?>) -> some View {
        contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { openId.closeRow() })
    }

    /// On the ScrollView.
    func closesOpenRowOnScroll(_ openId: Binding<String?>) -> some View {
        onScrollPhaseChange { _, phase in if phase == .interacting { openId.closeRow() } }
    }
}

private extension Binding where Value == String? {
    func closeRow() {
        if wrappedValue != nil { withAnimation(.snappy) { wrappedValue = nil } }
    }
}

/// Starts only when the finger goes left, or either way on an open row.
struct LeftSwipe: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let moved: (CGFloat) -> Void
    let ended: (_ distance: CGFloat, _ speed: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.isOpen = isOpen
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.isOpen = isOpen }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let distance = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: moved(distance)
        case .ended: ended(distance, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) && (isOpen || speed.x < 0)
        }

        /// Scrolling and sliding the page back wait until this one has said no.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}
