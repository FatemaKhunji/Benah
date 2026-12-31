// JoinThePiecesView.swift
// Task A1 (Onboarding), owner: Sarah. "Join the pieces": the very first moment the app
// is opened on a phone (never again after that).
//
// The coral and teal panes of the Benah mark float apart around the navy stem. Drag one
// close to the B and it snaps into place; when both are in, the overlap glows purple
// ("where shares overlap, everything stays visible"), the phone gives a success tap,
// and the onboarding continues with the waving hand.
//
// Made to be friendly, never a blocker:
//   • a ghost finger shows the drag until the first touch
//   • a piece only has to come CLOSE (it snaps the rest of the way); tapping it works too
//   • after 5 seconds without a touch the pieces join by themselves
//   • Skip is always in the corner
//   • VoiceOver: one button, "Join the pieces"; Reduce Motion: joins straight away

import SwiftUI

struct JoinThePiecesView: View {
    let onJoined: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn

    /// Where each pane starts, away from its place in the B (in points).
    private static let coralStart = CGSize(width: -95, height: -150)
    private static let tealStart = CGSize(width: 95, height: 150)
    /// Closer than this to its place = snap in.
    private static let snapDistance: CGFloat = 70
    private let markSize: CGFloat = 160

    @State private var coralOffset = JoinThePiecesView.coralStart
    @State private var tealOffset = JoinThePiecesView.tealStart
    @State private var coralDrag: CGSize = .zero
    @State private var tealDrag: CGSize = .zero
    @State private var coralIn = false
    @State private var tealIn = false
    @State private var floating = false
    @State private var touched = false
    @State private var glow = false
    @State private var snapCount = 0
    @State private var done = false

    private var bothIn: Bool { coralIn && tealIn }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { joinAll() }
                    .benahFont(.labelM)
                    .foregroundStyle(WelcomePalette.body)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, Space.s20)

            Spacer()

            ZStack {
                // Purple glow behind the finished mark.
                Circle()
                    .fill(Color.benah.logoPurple.opacity(0.35))
                    .frame(width: markSize * 1.3, height: markSize * 1.3)
                    .blur(radius: 30)
                    .scaleEffect(glow ? 1 : 0.4)
                    .opacity(glow ? 1 : 0)

                // The navy / cream stem stays where it is; a faint outline shows the B.
                ZStack {
                    BenahLogoPart(part: .coral).stroke(WelcomePalette.body.opacity(0.25),
                                                       style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                    BenahLogoPart(part: .teal).stroke(WelcomePalette.body.opacity(0.25),
                                                      style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                    BenahLogoPart(part: .stem).fill(Color.benah.logoStem)
                }
                .frame(width: markSize, height: markSize)
                .opacity(bothIn ? 0 : 1)

                piece(.coral)
                piece(.teal)

                // Purple overlap once both panes are in.
                BenahLogoPart(part: .teal).fill(Color.benah.logoPurple)
                    .mask(BenahLogoPart(part: .coral).fill(.black))
                    .frame(width: markSize, height: markSize)
                    .opacity(bothIn ? 1 : 0)
                BenahLogoPart(part: .stem).fill(Color.benah.logoStem)
                    .frame(width: markSize, height: markSize)
                    .opacity(bothIn ? 1 : 0)

                ghostFinger
            }
            .frame(height: 420)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Benah logo in pieces")
            .accessibilityHint("Double-tap to join the pieces.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { joinAll() }

            Spacer()

            VStack(spacing: Space.s8) {
                Text(bothIn ? "Better together." : "Bring the pieces together")
                    .benahFont(.title2)
                    .foregroundStyle(WelcomePalette.title)
                    .contentTransition(.opacity)
                Text(bothIn ? "That's Benah: shares that overlap stay visible to everyone."
                            : "Drag a piece onto the B.")
                    .benahFont(.bodyM)
                    .foregroundStyle(WelcomePalette.body)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.s24)
            .padding(.bottom, Space.s32 + Space.s16)
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .medium), trigger: snapCount)
        .sensoryFeedback(.success, trigger: bothIn) { _, new in new }
        .onAppear {
            if reduceMotion || voiceOverOn {
                joinAll()
            } else {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { floating = true }
            }
        }
        .task {
            // Nobody touched it? Join by themselves after 5 seconds.
            try? await Task.sleep(for: .seconds(5))
            if !touched && !bothIn { joinAll() }
        }
    }

    // MARK: - One pane

    private enum Part { case coral, teal }

    private func piece(_ part: Part) -> some View {
        let isIn = part == .coral ? coralIn : tealIn
        let base = part == .coral ? coralOffset : tealOffset
        let drag = part == .coral ? coralDrag : tealDrag
        let bob: CGFloat = (!isIn && floating) ? (part == .coral ? -8 : 8) : 0

        return BenahLogoPart(part: part == .coral ? .coral : .teal)
            .fill(part == .coral ? Color.benah.logoCoral : Color.benah.logoTeal)
            .frame(width: markSize, height: markSize)
            .contentShape(BenahLogoPart(part: part == .coral ? .coral : .teal))
            .shadow(color: .black.opacity(isIn ? 0 : 0.18), radius: 10, y: 6)
            .scaleEffect(isIn ? 1 : 1.04)
            .offset(x: base.width + drag.width, y: base.height + drag.height + bob)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard !isIn else { return }
                        touched = true
                        if part == .coral { coralDrag = value.translation } else { tealDrag = value.translation }
                    }
                    .onEnded { value in
                        guard !isIn else { return }
                        let end = CGSize(width: base.width + value.translation.width,
                                         height: base.height + value.translation.height)
                        if hypot(end.width, end.height) < Self.snapDistance {
                            snapIn(part)
                        } else {
                            withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
                                if part == .coral { coralOffset = end; coralDrag = .zero }
                                else { tealOffset = end; tealDrag = .zero }
                            }
                        }
                    }
            )
            .onTapGesture { touched = true; snapIn(part) }   // tapping a piece works too
            .zIndex(isIn ? 0 : 1)
    }

    private func snapIn(_ part: Part) {
        withAnimation(.spring(duration: 0.45, bounce: 0.45)) {
            if part == .coral {
                coralOffset = .zero; coralDrag = .zero; coralIn = true
            } else {
                tealOffset = .zero; tealDrag = .zero; tealIn = true
            }
        }
        snapCount += 1
        if coralIn && tealIn { celebrate() }
    }

    private func joinAll() {
        guard !done else { return }
        withAnimation(.spring(duration: 0.6, bounce: 0.35)) {
            coralOffset = .zero; tealOffset = .zero
            coralDrag = .zero; tealDrag = .zero
            coralIn = true; tealIn = true
        }
        celebrate()
    }

    /// Purple glow, then hand over to the waving greeting.
    private func celebrate() {
        guard !done else { return }
        done = true
        withAnimation(.easeOut(duration: 0.5).delay(0.2)) { glow = true }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            onJoined()
        }
    }

    // MARK: - Ghost finger

    /// A see-through finger that drags the coral piece towards the B, until the first touch.
    private var ghostFinger: some View {
        Image(systemName: "hand.point.up.left.fill")
            .font(.system(size: 40))
            .foregroundStyle(WelcomePalette.accent.opacity(0.55))
            .offset(x: floating ? -30 : Self.coralStart.width + 10,
                    y: floating ? -40 : Self.coralStart.height + 40)
            .opacity(touched || bothIn ? 0 : 1)
            .animation(.easeInOut(duration: 0.3), value: touched)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

#Preview("Light") { JoinThePiecesView(onJoined: {}).background(WelcomePalette.background) }
#Preview("Dark") {
    JoinThePiecesView(onJoined: {}).background(WelcomePalette.background).preferredColorScheme(.dark)
}
