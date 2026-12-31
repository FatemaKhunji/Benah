// OnboardingView.swift
// Tasks A1 + A2 (Onboarding + Welcome), owner: Sarah.
//
// The first screen for anyone who is NOT logged in. Three ways into the app:
//
//   New user (first time on this phone)
//     Splash → 1. Join the pieces → 2. the logo waves "Ahlan!" →
//     3. the three feature pages (Jam'iya, Qattah, Lammah) → 4. Welcome → sign up → Home
//   Returning user, signed out
//     Splash → 4. Welcome → log in → Home
//   Returning user, still signed in
//     Splash → Home (RootView never shows this screen)
//
//   1. Join the pieces: drag the coral and teal panes onto the B (JoinThePiecesView).
//   2. Greeting (≈2 s): the coral pane lifts off the stem like an arm and waves.
//   3. Feature pages: Next → Next → Get started, Skip on top (OnboardingPagesView).
//   4. Welcome:
//
//   ┌─────────────────────────────────────────────┐
//   │  (soft coral / teal / amber clouds drift    │  ← WelcomeAmbientBackground
//   │   slowly behind everything)                 │
//   │     (Jam'iya)  [ still B ]  (Lammah)        │  ← WelcomeOrbitLogo: the features
//   │            (Qattah)                         │    circle the B, one lap / 18 s
//   │                    Benah                    │
//   │                    بينّه                     │
//   │       Save, plan and split, together.       │
//   │  [ Sign up ]                                │  → mobile number (+973) → code
//   │    I already have an account                │  → log in
//   └─────────────────────────────────────────────┘
//
// Welcome is deliberately calm: the onboarding before it is full of motion, it is
// where people decide, and returning users see it after every sign-out. So the B stays
// still, the features circle it slowly and the background drifts; there is no sound
// (the splash already plays Benah's). On arrival the logo, the title and the buttons
// come in once, one after another (≈0.8 s).
//
// Light mode: light canvas; dark mode: near-black canvas (WelcomePalette).
// Reduce Motion: no greeting animation, still background, no entrance movement.

import SwiftUI

struct OnboardingView: View {
    let onCreateAccount: () -> Void
    let onLogIn: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase { case join, greeting, pages, welcome }
    @State private var phase: Phase
    @State private var showGreetingText = false
    @State private var waveCount = 0
    /// Welcome's one-time entrance: false until the screen appears.
    @State private var welcomeShown = false

    /// First time on this phone? Then the puzzle, the wave and the feature pages play once.
    @AppStorage("hasJoinedPieces") private var hasJoinedPieces = false

    init(onCreateAccount: @escaping () -> Void, onLogIn: @escaping () -> Void) {
        self.onCreateAccount = onCreateAccount
        self.onLogIn = onLogIn
        let joinedBefore = UserDefaults.standard.bool(forKey: "hasJoinedPieces")
        // Returning users skip straight to the welcome screen.
        _phase = State(initialValue: joinedBefore ? .welcome : .join)
    }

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
            case .pages:
                OnboardingPagesView(onFinish: finishPages)
                    .transition(.opacity)
            case .welcome:
                ZStack {
                    WelcomeAmbientBackground()
                    welcome
                }
                .transition(.opacity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.impact(weight: .light), trigger: waveCount)
        .task(id: phase == .greeting) { if phase == .greeting { await playGreeting() } }
    }

    // MARK: - 2. Greeting

    private var greeting: some View {
        VStack(spacing: Space.s20) {
            LivelyBenahMark(waveTrigger: waveCount)
                .frame(width: 160, height: 160)

            VStack(spacing: 2) {
                Text("Ahlan!").benahFont(.displayLarge)
                Text("أهلاً").benahFont(.arTitle)
            }
            .foregroundStyle(WelcomePalette.accent)
            .multilineTextAlignment(.center)
            .opacity(showGreetingText ? 1 : 0)
            .offset(y: showGreetingText ? 0 : 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ahlan! Welcome to Benah")
    }

    private func playGreeting() async {
        guard phase == .greeting else { return }
        guard !reduceMotion else {
            try? await Task.sleep(for: .seconds(0.8))
            phase = .pages
            return
        }
        try? await Task.sleep(for: .seconds(0.2))
        withAnimation(.easeOut(duration: 0.4)) { showGreetingText = true }   // "Ahlan!" fades in
        waveCount += 1                                                      // the logo waves + tap
        try? await Task.sleep(for: .seconds(2.0))
        withAnimation(.easeInOut(duration: 0.45)) { phase = .pages }
    }

    /// The pieces were joined (or skipped): remember it, then wave hello.
    private func finishJoin() {
        hasJoinedPieces = true
        withAnimation(.easeInOut(duration: 0.3)) { phase = .greeting }
    }

    /// Get started (or Skip) on the feature pages: on to the welcome screen.
    private func finishPages() {
        withAnimation(.easeInOut(duration: 0.45)) { phase = .welcome }
    }

    // MARK: - 4. Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: Space.s24)

            // A still B with Jam'iya, Lammah and Qattah circling it slowly
            // (WelcomeOrbitLogo). The B settles in first, then the dots come out of it.
            WelcomeOrbitLogo(shown: welcomeShown)
                .scaleEffect(welcomeShown || reduceMotion ? 1 : 0.9)
                .opacity(welcomeShown ? 1 : 0)
                .animation(entrance(delay: 0.05), value: welcomeShown)

            VStack(spacing: Space.s8) {
                VStack(spacing: 0) {
                    Text("Benah")
                        .benahFont(.displayLarge)
                    Text("بينّه")
                        .benahFont(.arTitle)
                }
                .foregroundStyle(WelcomePalette.title)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Text("Save, plan and split, together.")
                    .benahFont(.bodyL)
                    .foregroundStyle(WelcomePalette.body)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, Space.s32)
            .padding(.horizontal, Space.s24)
            .offset(y: welcomeShown || reduceMotion ? 0 : 14)
            .opacity(welcomeShown ? 1 : 0)
            .animation(entrance(delay: 0.2), value: welcomeShown)

            Spacer(minLength: Space.s24)

            VStack(spacing: Space.s4) {
                WelcomePrimaryButton(title: "Sign up", action: onCreateAccount)
                WelcomeTextButton(title: "I already have an account", action: onLogIn)
            }
            .offset(y: welcomeShown || reduceMotion ? 0 : 24)
            .opacity(welcomeShown ? 1 : 0)
            .animation(entrance(delay: 0.35), value: welcomeShown)
        }
        .padding(.horizontal, Space.s24)
        .padding(.bottom, Space.s8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .onAppear(perform: showWelcome)
    }

    /// Logo, then title, then buttons, one after another (≈0.8 s in total): each part
    /// has its own `.animation(entrance(delay:))`, so one change plays them in turn.
    private func showWelcome() {
        welcomeShown = true
    }

    /// The entrance spring for one part of Welcome. Reduce Motion: a quick fade, no delay.
    private func entrance(delay: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.7, bounce: 0.25).delay(delay)
    }
}

#Preview("Light") { OnboardingView(onCreateAccount: {}, onLogIn: {}).environment(ToastCenter()) }
#Preview("Dark") {
    OnboardingView(onCreateAccount: {}, onLogIn: {}).environment(ToastCenter()).preferredColorScheme(.dark)
}
