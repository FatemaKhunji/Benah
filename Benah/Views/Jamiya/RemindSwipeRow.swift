// RemindSwipeRow.swift
// Task: J7 · Active round & reminders
//
// A member's row that slides left to show Remind. Sliding never sends anything: only a tap on the button does.
//
// 📘 Learning note: the slide is UIKit's own pan recognizer. It can say no before it starts, so a
// vertical drag still scrolls and a drag to the right still slides the page back.

import SwiftUI

struct RemindSwipeRow<Content: View>: View {
    let id: String
    let name: String
    /// False for an hour after a reminder: the button says so, and does nothing.
    let isReady: Bool
    /// The one open row of the page.
    @Binding var openId: String?
    /// The button's colour: the module's own.
    var color = Color.benah.jamiya
    /// False when this person has nothing to be reminded of: only `others` show.
    var canRemind = true
    /// More round buttons after Remind (Qattah: Mark paid, Remove).
    var others: [SwipeAction] = []
    let remind: () -> Void
    @ViewBuilder let content: Content

    /// How far the finger moved, while it's down.
    @State private var drag: CGFloat?
    @ScaledMetric(relativeTo: .caption) private var buttonWidth: CGFloat = 116

    private var isOpen: Bool { openId == id }
    private var openWidth: CGFloat {
        (canRemind ? remindWidth + Space.s12 : 0) + CGFloat(others.count) * (circle + Space.s12)
    }
    private let circle: CGFloat = 44
    /// With very large text it leaves room for the others.
    private var remindWidth: CGFloat { others.isEmpty ? buttonWidth : min(buttonWidth, 132) }
    private var offset: CGFloat {
        min(0, max(-openWidth - 24, (isOpen ? -openWidth : 0) + (drag ?? 0)))
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: Space.s12) {
                if canRemind { button }
                ForEach(others, id: \.title) { otherButton($0) }
            }
                .opacity(min(1, -offset / openWidth))
                .accessibilityHidden(!isOpen)
            content
                .background(Color.benah.bgSurface)
                .offset(x: offset)
                // Open: a tap closes it (see the page) and opens nothing.
                .allowsHitTesting(!isOpen)
                .accessibilityActions {
                    if canRemind && isReady { Button("Remind \(name)", action: remind) }
                    ForEach(others, id: \.title) { item in Button("\(item.title) \(name)", action: item.action) }
                }
        }
        .contentShape(Rectangle())
        .clipped()
        .gesture(LeftSwipe(isOpen: isOpen, moved: { move($0) }, ended: { end($0, speed: $1) }))
    }

    private var button: some View {
        Button {
            withAnimation(.snappy) { openId = nil }
            remind()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isReady ? "bell.fill" : "checkmark").font(.system(size: 13, weight: .semibold))
                Text(isReady ? "Remind" : "Reminded").benahFont(.captionStrong).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(isReady ? Color.white : Color.benah.textSecondary)
            .frame(width: remindWidth)
            .frame(minHeight: 40)
            .background(isReady ? color : Color.benah.bgSunken, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isReady)
        .needsConnection()
        .allowsHitTesting(isOpen)
        .accessibilityLabel(isReady ? "Remind \(name)" : "\(name) was reminded less than an hour ago")
    }

    private func otherButton(_ item: SwipeAction) -> some View {
        Button {
            withAnimation(.snappy) { openId = nil }
            item.action()
        } label: {
            BenahIconView(item.icon, size: 18)
                .foregroundStyle(Color.white)
                .frame(width: circle, height: circle)
                .background(item.tint, in: Circle())
        }
        .buttonStyle(.plain)
        .needsConnection()
        .allowsHitTesting(isOpen)
        .accessibilityLabel("\(item.title) \(name)")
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

/// Starts only when the finger goes left, or either way on an open row.
private struct LeftSwipe: UIGestureRecognizerRepresentable {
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
