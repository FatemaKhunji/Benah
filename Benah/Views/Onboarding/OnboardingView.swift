// OnboardingView.swift
// Tasks A1 + A2 (Onboarding + Welcome), owner: Sarah.
//
// The first screen for anyone who is NOT logged in (new users, re-installs, after
// Sign out). Logged-in users go Splash → Home and never see it.
//
//   0. Join the pieces (FIRST TIME ON THIS PHONE ONLY): the coral and teal panes float
//      apart; drag one to the B and it snaps into place (amber glow + haptic). A ghost
//      finger shows how, the pieces join by themselves after 5 s, and Skip is always
//      there, so nobody gets stuck. VoiceOver / Reduce Motion: joins by itself.
//   1. Greeting (≈2 s): a hand rises from behind the mark and waves (Apple's own
//      "wiggle" symbol animation), with motion lines. "Ahlan! أهلاً", or
//      "Welcome back, Fatima" if someone has logged in on this phone before.
//   2. The mark glides up into the header and the onboarding appears:
//
//   ┌──────────── Benah mark · Benah ─────────────┐
//   │          [ stacked feature cards ]          │  ← front card changes every 3.5 s;
//   │                                             │    cards move up the stack; swipe
//   │  Save together in a Jam'iya                 │    up/down or tap the dots to browse
//   │  Join a trusted circle, pay in…             │
//   │  ● ○ ○                                      │
//   │  [ Create account ]                         │
//   │    I already have an account                │
//   └─────────────────────────────────────────────┘
//
// Light mode: light canvas; dark mode: brand navy (WelcomePalette).
// Accessibility: the explanation is one adjustable element (swipe up/down).
// Reduce Motion: no greeting animation, no automatic changes, cross-fades only.

import SwiftUI

struct OnboardingView: View {
    let onCreateAccount: () -> Void
    let onLogIn: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var markSpace

    private enum Phase { case join, greeting, content }
    @State private var phase: Phase
    @State private var showHand = false
    @State private var waveCount = 0

    /// First time on this phone? Then the "Join the pieces" moment plays once.
    @AppStorage("hasJoinedPieces") private var hasJoinedPieces = false
    /// Saved by RootView whenever someone logs in, for "Welcome back, Fatima".
    @AppStorage("lastFirstName") private var lastFirstName = ""
    @State private var current = 0
    @State private var userIsBrowsing = false

    private let features = OnboardingFeature.all
    private let autoAdvanceEvery: Duration = .seconds(3.5)

    init(onCreateAccount: @escaping () -> Void, onLogIn: @escaping () -> Void) {
        self.onCreateAccount = onCreateAccount
        self.onLogIn = onLogIn
        let joinedBefore = UserDefaults.standard.bool(forKey: "hasJoinedPieces")
        _phase = State(initialValue: joinedBefore ? .greeting : .join)
    }

    private var showContent: Bool { phase == .content }
    var body: some View {
        ZStack {
            WelcomePalette.background.ignoresSafeArea()
            switch phase {
            case .join:
                JoinThePiecesView(onJoined: finishJoin)
                    .transition(.opacity)
            case .greeting:
                greeting
                    .transition(.opacity)
            case .content:
                content
                    .transition(.opacity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.impact(weight: .light), trigger: waveCount)
        .task(id: phase == .greeting) { if phase == .greeting { await playGreeting() } }
        .task(id: showContent && !userIsBrowsing) { await autoAdvance() }
    }

    // MARK: - 1. Greeting

    private var greeting: some View {
        VStack(spacing: Space.s20) {
            ZStack(alignment: .topTrailing) {
                hand                                    // behind the mark: it rises out of it
                LivelyBenahMark()
                    .matchedGeometryEffect(id: "mark", in: markSpace)
                    .frame(width: 150, height: 150)
            }
            .frame(width: 150, height: 150)

            VStack(spacing: 2) {
                if lastFirstName.isEmpty {
                    Text("Ahlan!").benahFont(.displayLarge)
                    Text("أهلاً").benahFont(.arTitle)
                } else {
                    Text("Welcome back,").benahFont(.title2)
                    Text(lastFirstName).benahFont(.displayLarge)
                }
            }
            .foregroundStyle(WelcomePalette.accent)
            .multilineTextAlignment(.center)
            .opacity(showHand || waveCount > 0 ? 1 : 0)       // stays while the hand settles
            .offset(y: showHand || waveCount > 0 ? 0 : 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lastFirstName.isEmpty ? "Ahlan! Welcome to Benah" : "Welcome back, \(lastFirstName)")
    }

    /// An amber hand that rises from behind the top-right of the mark and waves, using
    /// Apple's own "wiggle" symbol animation (smooth and natural), with motion lines.
    private var hand: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "hand.wave.fill")
                .font(.system(size: 58))
                .foregroundStyle(Color.benah.logoAmber)
                .symbolEffect(.wiggle, options: .repeat(2).speed(0.9), value: waveCount)
                .rotationEffect(.degrees(showHand ? 12 : -25), anchor: .bottomLeading)

            // Two little motion lines beside the hand while it waves.
            VStack(alignment: .leading, spacing: 5) {
                Capsule().frame(width: 14, height: 3.5)
                Capsule().frame(width: 9, height: 3.5)
            }
            .foregroundStyle(Color.benah.logoAmber.opacity(0.8))
            .rotationEffect(.degrees(-35))
            .offset(x: 22, y: -2)
            .opacity(showHand && waveCount > 0 ? 1 : 0)
            .animation(.easeInOut(duration: 0.3).delay(0.1), value: waveCount)
        }
        .offset(x: showHand ? 46 : 6, y: showHand ? -40 : 24)
        .opacity(showHand ? 1 : 0)
        .accessibilityHidden(true)
    }

    private func playGreeting() async {
        guard phase == .greeting else { return }
        guard !reduceMotion else {
            try? await Task.sleep(for: .seconds(0.8))
            phase = .content
            return
        }
        try? await Task.sleep(for: .seconds(0.25))
        withAnimation(.spring(duration: 0.55, bounce: 0.35)) { showHand = true }   // rise
        try? await Task.sleep(for: .seconds(0.45))
        waveCount += 1                                                             // wave + tap
        try? await Task.sleep(for: .seconds(1.4))
        withAnimation(.easeIn(duration: 0.25)) { showHand = false }                // settle back
        try? await Task.sleep(for: .seconds(0.15))
        withAnimation(.spring(duration: 0.7, bounce: 0.2)) { phase = .content }
    }

    /// The pieces were joined (or skipped): remember it, then wave hello.
    private func finishJoin() {
        hasJoinedPieces = true
        withAnimation(.easeInOut(duration: 0.3)) { phase = .greeting }
    }

    // MARK: - 2. Onboarding

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(maxWidth: .infinity)
                .padding(.top, Space.s8)

            Spacer(minLength: Space.s16)

            cardStack
                .frame(height: 250)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(swipe)

            Spacer(minLength: Space.s24)

            explanation
                .frame(minHeight: 150, alignment: .top)

            dots
                .padding(.top, Space.s16)

            VStack(spacing: Space.s4) {
                WelcomePrimaryButton(title: "Create account", action: onCreateAccount)
                WelcomeTextButton(title: "I already have an account", action: onLogIn)
            }
            .padding(.top, Space.s24)
        }
        .padding(.horizontal, Space.s24)
        .padding(.bottom, Space.s8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        HStack(spacing: Space.s8) {
            LivelyBenahMark()
                .matchedGeometryEffect(id: "mark", in: markSpace)
                .frame(width: 32, height: 32)
            Text("Benah")
                .benahFont(.title3)
                .foregroundStyle(WelcomePalette.accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Benah")
        .accessibilityAddTraits(.isHeader)
    }

    private var cardStack: some View {
        ZStack {
            ForEach(features.indices, id: \.self) { index in
                let depth = (index - current + features.count) % features.count   // 0 = front
                FeatureCard(feature: features[index])
                    .scaleEffect(1 - CGFloat(depth) * 0.08)
                    .offset(y: CGFloat(depth) * -30)
                    .opacity(1 - Double(depth) * 0.3)
                    .zIndex(Double(features.count - depth))
            }
        }
        .offset(y: 30)
        .accessibilityHidden(true)
    }

    private var explanation: some View {
        let feature = features[current]
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text(feature.title)
                    .benahFont(.title1)
                    .foregroundStyle(WelcomePalette.title)
                Text(feature.message)
                    .benahFont(.bodyL)
                    .foregroundStyle(WelcomePalette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(current)
            .transition(reduceMotion ? .opacity : .push(from: .bottom))
        }
        .clipped()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(feature.title). \(feature.message)")
        .accessibilityValue("Feature \(current + 1) of \(features.count)")
        .accessibilityHint("Swipe up or down to hear another feature.")
        .accessibilityAdjustableAction { direction in
            userIsBrowsing = true
            switch direction {
            case .increment: show(current + 1)
            case .decrement: show(current - 1)
            @unknown default: break
            }
        }
    }

    private var dots: some View {
        HStack(spacing: Space.s8) {
            ForEach(features.indices, id: \.self) { index in
                Button { userIsBrowsing = true; show(index) } label: {
                    Capsule()
                        .fill(WelcomePalette.accent.opacity(index == current ? 1 : 0.3))
                        .frame(width: index == current ? 24 : 8, height: 8)
                        .frame(height: 24)              // bigger tap area
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)              // the text above is the adjustable element
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
    }

    // MARK: - Behaviour

    /// Swipe up = next feature, swipe down = previous.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                if value.translation.height < -30 { userIsBrowsing = true; show(current + 1) }
                if value.translation.height > 30 { userIsBrowsing = true; show(current - 1) }
            }
    }

    private func show(_ index: Int) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.2)) {
            current = (index + features.count) % features.count
        }
    }

    /// Next feature every few seconds, until the user takes over (or with Reduce Motion).
    private func autoAdvance() async {
        guard showContent, !reduceMotion, !userIsBrowsing else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: autoAdvanceEvery)
            if Task.isCancelled { return }
            show(current + 1)
        }
    }
}

// MARK: - Content

/// One feature: the card and its explanation (Figma onboarding copy; Lammah and Qattah
/// reworded as agreed with the team).
struct OnboardingFeature {
    let module: Module
    let title: String
    let message: String
    let cardDetail: String
    let cardValue: String

    static let all = [
        OnboardingFeature(module: .jamiya,
                          title: "Save together in a Jam'iya",
                          message: "Join a trusted circle, pay in each month and choose when you'd like your payout.",
                          cardDetail: "Your turn: March", cardValue: "BD 1,200"),
        OnboardingFeature(module: .lammah,
                          title: "Plan a Lammah with ease",
                          message: "Find a date that works for everyone, vote on the place and share the costs fairly.",
                          cardDetail: "Friday · 8 going", cardValue: "Majlis"),
        OnboardingFeature(module: .qattah,
                          title: "Split bills with Qattah",
                          message: "No more awkward money talk. Scan a receipt, pick what you had and collect in a few taps.",
                          cardDetail: "Dinner split 4 ways", cardValue: "BD 18.500"),
    ]
}

/// A "wallet card" for one feature: icon + name on top, detail and a big value below.
private struct FeatureCard: View {
    let feature: OnboardingFeature

    private var fill: Color {
        switch feature.module {
        case .jamiya: Color.benah.jamiyaSolid
        case .lammah: Color.benah.lammahSolid
        case .qattah: Color.benah.qattahSolid
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s8) {
                BenahIconView(feature.module.icon, size: 18)
                Text(feature.module.displayName).benahFont(.title3)
            }
            Spacer()
            Text(feature.cardDetail)
                .benahFont(.bodyM)
                .opacity(0.85)
            Text(feature.cardValue)
                .benahFont(.amountL)
        }
        .foregroundStyle(.white)
        .padding(Space.s20)
        .frame(width: 290, height: 170, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
    }
}

#Preview("Light") { OnboardingView(onCreateAccount: {}, onLogIn: {}) }
#Preview("Dark") { OnboardingView(onCreateAccount: {}, onLogIn: {}).preferredColorScheme(.dark) }
