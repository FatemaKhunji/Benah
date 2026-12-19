// OnboardingPagesView.swift
// Task A1 (Splash & onboarding), owner: Sarah.
// Figma: "00 · Launch & onboarding" → Onboarding-Jamiya / -Lammah / -Qattah.
//
// The three feature pages, shown the first time after the logo waves hello
// (see OnboardingView). Get started and Skip both go on to the welcome cards.
//
// Layout (iPhone 393 × 852 in Figma):
//   top bar      العربية ............ Skip
//   illustration 260 × 260 tinted square, white circle, module icon
//   copy         Title/1 headline + Body/L message
//   page dots    active dot is a 24 × 8 pill
//   button       Next → Next → Get started
//
// Swiping the illustration/copy area changes page, like the Figma "Swipe area".
// Each page animates in when it comes on screen (off with Reduce Motion).

import SwiftUI

struct OnboardingPagesView: View {
    @State private var model: OnboardingPagesViewModel
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(onFinish: @escaping () -> Void) {
        _model = State(initialValue: OnboardingPagesViewModel(onFinish: onFinish))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            // iPad: the page sits in the middle of the screen as one block, instead of
            // the picture at the top and the button far away at the bottom.
            if isRegular { Spacer(minLength: Space.s24) }

            pager
                .frame(maxWidth: 480)
                .frame(maxHeight: isRegular ? 680 : .infinity)

            if isRegular { Spacer(minLength: Space.s24) }
        }
        .frame(maxWidth: .infinity)
        // No background of its own: OnboardingView draws the welcome background.
    }

    /// iPad (and large iPhones in landscape) report a "regular" width.
    private var isRegular: Bool { horizontalSizeClass == .regular }

    // MARK: - Pages, dots and button

    private var pager: some View {
        VStack(spacing: 0) {
            TabView(selection: $model.currentModule) {
                ForEach(model.pages) { page in
                    OnboardingPageView(page: page, isActive: page.module == model.currentModule)
                        .tag(page.module)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue("Page \(index(of: page) + 1) of \(model.pages.count)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.currentModule)

            PageDots(count: model.pages.count, current: model.currentIndex)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s24)

            Spacer(minLength: Space.s24)

            Button(model.primaryButtonTitle) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    model.primaryButtonTapped()
                }
            }
            .buttonStyle(.benah(.primary))
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s20)
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            Button {
                // The Arabic / RTL version is task feature/arabic-rtl.
                // Until then the button explains instead of doing nothing.
                toasts.show("Arabic is coming soon.", tone: .info, reduceMotion: reduceMotion)
            } label: {
                Text("العربية")
                    .benahFont(.arLabel)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("Switch to Arabic")

            Spacer()

            Button("Skip") { model.skip() }
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)
                .frame(minHeight: 44)
                .accessibilityHint("Skips the introduction.")
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s4)
    }

    private func index(of page: OnboardingPage) -> Int {
        model.pages.firstIndex(of: page) ?? 0
    }
}

// MARK: - One page

private struct OnboardingPageView: View {
    let page: OnboardingPage
    /// True while this page is on screen. Each time it becomes true the page animates in.
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var playCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            OnboardingIllustration(module: page.module, playCount: playCount)
                .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: Space.s12) {
                Text(page.title)
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(page.message)
                    .benahFont(.bodyL)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.s24)
            // The words slide up a little after the picture.
            .keyframeAnimator(initialValue: TextMotion(), trigger: playCount) { content, value in
                content
                    .opacity(value.opacity)
                    .offset(y: value.offset)
            } keyframes: { _ in
                KeyframeTrack(\.offset) {
                    MoveKeyframe(16)
                    LinearKeyframe(16, duration: 0.15)
                    SpringKeyframe(0, duration: 0.5, spring: .smooth)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0)
                    LinearKeyframe(0, duration: 0.15)
                    LinearKeyframe(1, duration: 0.35)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 48)
        .onChange(of: isActive, initial: true) { _, active in
            if active && !reduceMotion { playCount += 1 }
        }
    }
}

private struct TextMotion {
    var offset: Double = 0
    var opacity: Double = 1
}

/// Figma "Illustration · jamiya / lammah / qattah": a 260 pt tinted rounded square,
/// a 150 pt white circle and the 72 pt module icon, in the Benah logo's colours
/// (Jam'iya amber, Lammah coral, Qattah teal; see `Module.logoShade`).
///
/// Animation (plays each time the page comes on screen):
///   • the square and circle pop in, then the icon
///   • Jam'iya: the circle of people turns once, like members taking turns
///   • Lammah: the group hops, like friends getting together
///   • Qattah: the split chart tips into place, like a bill being divided
private struct OnboardingIllustration: View {
    let module: Module
    let playCount: Int

    var body: some View {
        // Per-feature icon motion (all 0 = no extra motion).
        let spinTo: Double = module == .jamiya ? 360 : 0
        let tiltFrom: Double = module == .qattah ? -25 : 0
        let hop: Double = module == .lammah ? -14 : 0

        RoundedRectangle(cornerRadius: 72, style: .continuous)
            .fill(module.logoTint)
            .frame(width: 260, height: 260)
            .overlay {
                Circle()
                    .fill(Color.benah.bgSurface)
                    .frame(width: 150, height: 150)
                    .keyframeAnimator(initialValue: 1.0, trigger: playCount) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            MoveKeyframe(0.5)
                            LinearKeyframe(0.5, duration: 0.1)
                            SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                        }
                    }
            }
            .overlay {
                BenahIconView(module.icon, size: 72)
                    .foregroundStyle(module.logoShade)
                    .keyframeAnimator(initialValue: IconMotion(), trigger: playCount) { content, value in
                        content
                            .scaleEffect(value.scale)
                            .rotationEffect(.degrees(value.rotation))
                            .offset(y: value.offsetY)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            MoveKeyframe(0)
                            LinearKeyframe(0, duration: 0.2)
                            SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                        }
                        KeyframeTrack(\.rotation) {
                            MoveKeyframe(tiltFrom)
                            LinearKeyframe(tiltFrom, duration: 0.3)
                            SpringKeyframe(spinTo, duration: 0.9, spring: .smooth)
                        }
                        KeyframeTrack(\.offsetY) {
                            MoveKeyframe(0)
                            LinearKeyframe(0, duration: 0.45)
                            CubicKeyframe(hop, duration: 0.16)
                            CubicKeyframe(0, duration: 0.16)
                            CubicKeyframe(hop / 2, duration: 0.12)
                            CubicKeyframe(0, duration: 0.12)
                        }
                    }
            }
            .keyframeAnimator(initialValue: 1.0, trigger: playCount) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.88)
                    SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct IconMotion {
    var scale: Double = 1
    var rotation: Double = 0
    var offsetY: Double = 0
}

// MARK: - Page dots

/// Figma "Page dots": 8 pt dots, 8 pt apart; the active one is a 24 × 8 navy pill.
private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: Space.s8) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color.benah.brandNavy : Color.benah.borderStrong)
                    .frame(width: index == current ? 24 : 8, height: 8)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: current)
        .accessibilityHidden(true) // each page already says "Page x of 3"
    }
}

#Preview("Light") {
    OnboardingPagesView(onFinish: {})
        .environment(ToastCenter())
}

#Preview("Dark") {
    OnboardingPagesView(onFinish: {})
        .environment(ToastCenter())
        .preferredColorScheme(.dark)
}

#Preview("iPad", traits: .portrait) {
    OnboardingPagesView(onFinish: {})
        .environment(\.horizontalSizeClass, .regular)
        .environment(ToastCenter())
}

// MARK: - Logo colours per feature

/// The onboarding pages and the welcome logo use the three colours of the Benah mark,
/// so the features feel like pieces of the logo: Jam'iya purple (its app colour), Lammah coral, Qattah teal.
extension Module {
    /// Icon colour: the logo colour, a little deeper so it reads well on the white circle.
    var logoShade: Color {
        switch self {
        case .jamiya: Color(lightHex: 0x7A3DAE, darkHex: 0xBF5AF2)
        case .lammah: Color(lightHex: 0xE05A45, darkHex: 0xEE6F5B)
        case .qattah: Color(lightHex: 0x1F9488, darkHex: 0x2BA59A)
        }
    }

    /// Tile colour: a light wash of the same logo colour.
    var logoTint: Color {
        switch self {
        case .jamiya: Color(lightHex: 0x9B5BD1, darkHex: 0xBF5AF2, lightAlpha: 0.16, darkAlpha: 0.28)
        case .lammah: Color(lightHex: 0xEE6F5B, darkHex: 0xEE6F5B, lightAlpha: 0.16, darkAlpha: 0.28)
        case .qattah: Color(lightHex: 0x2BA59A, darkHex: 0x2BA59A, lightAlpha: 0.16, darkAlpha: 0.28)
        }
    }
}
