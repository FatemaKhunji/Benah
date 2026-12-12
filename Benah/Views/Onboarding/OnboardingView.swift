// OnboardingView.swift
// Tasks A1 + A2 (Onboarding + Welcome), owner: Sarah.
//
// The first screen for anyone who is NOT logged in. Three ways into the app:
//
//   New user (first time on this phone)
//     Splash → 1. Join the pieces → 2. the logo waves "Ahlan!" →
//     3. the three feature pages (Jam'iya, Lammah, Qattah) → 4. Welcome → sign up → Home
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
//   │        [ Benah logo, then it turns into     │  ← LogoMorphView: B → Jam'iya →
//   │          Jam'iya → Lammah → Qattah → B ]    │    Lammah → Qattah → B, on a loop
//   │                    Benah                    │
//   │                    بينّه                     │
//   │       Save, plan and split, together.       │
//   │  [ Sign up ]                                │  → mobile number (+973) → code
//   │    I already have an account                │  → log in
//   └─────────────────────────────────────────────┘
//
// Light mode: light canvas; dark mode: brand navy (WelcomePalette).
// Reduce Motion: no greeting animation, the logo stays a B, cross-fades only.

import AVFoundation
import SwiftUI

struct OnboardingView: View {
    let onCreateAccount: () -> Void
    let onLogIn: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase { case join, greeting, pages, welcome }
    @State private var phase: Phase
    @State private var showGreetingText = false
    @State private var waveCount = 0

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
                welcome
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

            LogoMorphView()
                .frame(width: 220, height: 220)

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

            Spacer(minLength: Space.s24)

            VStack(spacing: Space.s4) {
                WelcomePrimaryButton(title: "Sign up", action: onCreateAccount)
                WelcomeTextButton(title: "I already have an account", action: onLogIn)
            }
        }
        .padding(.horizontal, Space.s24)
        .padding(.bottom, Space.s8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Logo morph

/// The welcome logo: the Benah B turns into the Jam'iya, Lammah and Qattah icons, one
/// after another, then back into the B, on a loop. Each icon sits on its tile in the
/// logo colour that the feature pages use (amber, coral, teal).
///
/// 📘 Learning note: `.id(step)` gives each shape its own identity, so when `step`
/// changes SwiftUI removes the old one and inserts the new one with `.transition`.
private struct LogoMorphView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step: Int, CaseIterable {
        case benah, jamiya, lammah, qattah

        /// Resources/Sounds/morph-….m4a, cut from the splash's ta-ta-DUM so they sound
        /// like Benah: the "ta" rising (Jam'iya, Lammah a third higher, Qattah a fifth
        /// higher) and a softer "DUM" when the B comes back.
        var soundName: String { "morph-\(self)" }
    }
    @State private var step: Step = .benah
    @State private var changes = 0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 64, style: .continuous)
                .fill(tileColor)
                .frame(width: 220, height: 220)

            Circle()
                .fill(Color.benah.bgSurface)
                .frame(width: 140, height: 140)
                .opacity(step == .benah ? 0 : 1)

            symbol
                .id(step)
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.4).combined(with: .opacity),
                    removal: .scale(scale: 1.4).combined(with: .opacity)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Benah: Jam'iya, Lammah and Qattah")
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(step == .benah ? 1.6 : 1.1))
                if Task.isCancelled { return }
                let next = Step(rawValue: (step.rawValue + 1) % Step.allCases.count) ?? .benah
                // A short "ta" for each change, only during the first round, so the
                // loop stays quiet after that.
                if changes < Step.allCases.count { MorphSound.play(next.soundName) }
                changes += 1
                withAnimation(.spring(duration: 0.55, bounce: 0.3)) { step = next }
            }
        }
    }

    @ViewBuilder private var symbol: some View {
        switch step {
        case .benah:
            BenahLogo(size: 150)
        case .jamiya:
            BenahIconView(Module.jamiya.icon, size: 72).foregroundStyle(Module.jamiya.logoShade)
        case .lammah:
            BenahIconView(Module.lammah.icon, size: 72).foregroundStyle(Module.lammah.logoShade)
        case .qattah:
            BenahIconView(Module.qattah.icon, size: 72).foregroundStyle(Module.qattah.logoShade)
        }
    }

    private var tileColor: Color {
        switch step {
        case .benah: Color.benah.bgSurface.opacity(0)
        case .jamiya: Module.jamiya.logoTint
        case .lammah: Module.lammah.logoTint
        case .qattah: Module.qattah.logoTint
        }
    }
}

// MARK: - Morph sound

/// Plays the welcome logo's sounds (cut from Benah's own splash sound). Like the splash
/// sound it uses the `.ambient` category: silent when the iPhone's silent switch is on,
/// and it mixes with music instead of stopping it.
@MainActor
private enum MorphSound {
    private static var player: AVAudioPlayer?

    static func play(_ name: String) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "m4a") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = 0.45
        player?.play()
    }
}

#Preview("Light") { OnboardingView(onCreateAccount: {}, onLogIn: {}).environment(ToastCenter()) }
#Preview("Dark") {
    OnboardingView(onCreateAccount: {}, onLogIn: {}).environment(ToastCenter()).preferredColorScheme(.dark)
}
