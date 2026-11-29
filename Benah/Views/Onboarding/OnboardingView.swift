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

import SwiftUI

struct OnboardingView: View {
    @State private var model: OnboardingViewModel
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(onFinish: @escaping () -> Void) {
        _model = State(initialValue: OnboardingViewModel(onFinish: onFinish))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            TabView(selection: $model.currentModule) {
                ForEach(model.pages) { page in
                    OnboardingPageView(page: page)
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
        .frame(maxWidth: 480)            // keeps it phone-shaped on iPad
        .frame(maxWidth: .infinity)
        .benahScreenBackground()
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
                .accessibilityHint("Skips the introduction and goes to log in.")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            OnboardingIllustration(module: page.module)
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

            Spacer(minLength: 0)
        }
        .padding(.top, 48)
    }
}

/// Figma "Illustration · jamiya / lammah / qattah": a 260 pt tinted rounded square,
/// a 150 pt white circle and the 72 pt module icon in the module colour.
private struct OnboardingIllustration: View {
    let module: Module

    var body: some View {
        RoundedRectangle(cornerRadius: 72, style: .continuous)
            .fill(module.tint)
            .frame(width: 260, height: 260)
            .overlay {
                Circle()
                    .fill(Color.benah.bgSurface)
                    .frame(width: 150, height: 150)
            }
            .overlay {
                BenahIconView(module.icon, size: 72)
                    .foregroundStyle(module.color)
            }
            .accessibilityHidden(true)
    }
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
