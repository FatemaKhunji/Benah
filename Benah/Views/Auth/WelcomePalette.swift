// WelcomePalette.swift
// Tasks A1/A2, owner: Sarah. Colours shared by Welcome and Onboarding.
// Light mode: the light canvas with navy text and buttons.
// Dark mode: the app's near-black canvas with white text and white buttons.

import SwiftUI

enum WelcomePalette {
    static let background = Color(lightHex: 0xF5F7FA, darkHex: 0x121417)
    static let title      = Color(lightHex: 0x1F1A24, darkHex: 0xFFFFFF)
    static let body       = Color(lightHex: 0x5F5768, darkHex: 0xE7ECF4)
    static let accent     = Color(lightHex: 0x263D60, darkHex: 0xFFFFFF)   // links, active dot
    static let buttonFill = Color(lightHex: 0x263D60, darkHex: 0xFFFFFF)
    static let buttonText = Color(lightHex: 0xFFFFFF, darkHex: 0x121417)
}

/// Big filled button: navy in light mode, white in dark mode.
struct WelcomePrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .benahFont(.button)
                .foregroundStyle(WelcomePalette.buttonText)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(WelcomePalette.buttonFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Text-only button in the accent colour.
struct WelcomeTextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .benahFont(.button)
                .foregroundStyle(WelcomePalette.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The Benah mark drawn from its pieces, so it can move.
/// • `breathing`: the coral and teal panes float gently apart and back.
/// • `waveTrigger`: each time it changes, the CORAL pane lifts off the stem like an arm
///   and waves hello twice, then settles back into the B (the onboarding greeting).
/// The stem is navy in light mode and cream in dark mode (Figma logo note).
struct LivelyBenahMark: View {
    var breathing: Bool = false
    var waveTrigger: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var out = false

    /// Where the coral pane meets the stem (bottom-left of the pane, in the 300 pt box):
    /// the "shoulder" it waves from.
    private static let shoulder = UnitPoint(x: 81.0 / 300, y: 156.0 / 300)

    var body: some View {
        let lift: CGFloat = (breathing && out && !reduceMotion) ? 1 : 0
        GeometryReader { proxy in
            let travel = proxy.size.width * 0.025 * lift
            ZStack {
                BenahLogoPart(part: .teal).fill(Color.benah.logoTeal)
                    .offset(y: travel)
                BenahLogoPart(part: .coral).fill(Color.benah.logoCoral)
                    .offset(y: -travel)
                    .keyframeAnimator(initialValue: WaveMotion(), trigger: waveTrigger) { content, value in
                        content.rotationEffect(.degrees(value.angle), anchor: Self.shoulder)
                    } keyframes: { _ in
                        KeyframeTrack(\.angle) {
                            SpringKeyframe(-34, duration: 0.35, spring: .snappy)   // arm up
                            CubicKeyframe(-18, duration: 0.17)                      // wave
                            CubicKeyframe(-34, duration: 0.17)
                            CubicKeyframe(-18, duration: 0.17)
                            CubicKeyframe(-30, duration: 0.17)
                            SpringKeyframe(0, duration: 0.5, spring: .bouncy)       // back in place
                        }
                    }
                // The purple overlap only shows while the panes are together.
                BenahLogoPart(part: .teal).fill(Color.benah.logoPurple)
                    .mask(BenahLogoPart(part: .coral).fill(.black))
                    .keyframeAnimator(initialValue: 1.0, trigger: waveTrigger) { content, opacity in
                        content.opacity(opacity * (1 - 0.5 * lift))
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0, duration: 0.15)
                            LinearKeyframe(0, duration: 1.0)
                            LinearKeyframe(1, duration: 0.35)
                        }
                    }
                BenahLogoPart(part: .stem).fill(Color.benah.logoStem)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear {
            guard breathing, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { out = true }
        }
        .accessibilityHidden(true)
    }
}

private struct WaveMotion {
    var angle: Double = 0
}
