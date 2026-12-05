// OnboardingView.swift
// Task A1 (Splash & onboarding), owner: Sarah.
// Figma: "00 · Launch & onboarding" → Onboarding-Jamiya / -Lammah / -Qattah.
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

struct OnboardingView: View {
    @State private var model: OnboardingViewModel
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(onFinish: @escaping () -> Void) {
        _model = State(initialValue: OnboardingViewModel(onFinish: onFinish))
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
        .benahScreenBackground()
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
/// a 150 pt white circle and the 72 pt module icon in the module colour.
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
            .fill(module.tint)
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
                    .foregroundStyle(module.color)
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
    OnboardingView(onFinish: {})
        .environment(ToastCenter())
}

#Preview("Dark") {
    OnboardingView(onFinish: {})
        .environment(ToastCenter())
        .preferredColorScheme(.dark)
}

#Preview("iPad", traits: .portrait) {
    OnboardingView(onFinish: {})
        .environment(\.horizontalSizeClass, .regular)
        .environment(ToastCenter())
}
