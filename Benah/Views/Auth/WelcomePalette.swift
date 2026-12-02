// WelcomePalette.swift
// Tasks A1/A2, owner: Sarah. Colours shared by Welcome and Onboarding.
// Light mode: the light canvas with navy text and buttons.
// Dark mode: deep brand navy with white text and white buttons.

import SwiftUI

enum WelcomePalette {
    static let background = Color(lightHex: 0xF5F7FA, darkHex: 0x1A2B45)
    static let title      = Color(lightHex: 0x1F1A24, darkHex: 0xFFFFFF)
    static let body       = Color(lightHex: 0x5F5768, darkHex: 0xE7ECF4)
    static let accent     = Color(lightHex: 0x263D60, darkHex: 0xFFFFFF)   // links, active dot
    static let buttonFill = Color(lightHex: 0x263D60, darkHex: 0xFFFFFF)
    static let buttonText = Color(lightHex: 0xFFFFFF, darkHex: 0x1A2B45)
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

/// The Benah mark drawn from its pieces, so it can move. `breathing` makes the coral
/// and teal panes float gently apart and back, like a mascot breathing (Welcome).
/// The stem is navy in light mode and cream in dark mode (Figma logo note).
struct LivelyBenahMark: View {
    var breathing: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var out = false

    var body: some View {
        let lift: CGFloat = (breathing && out && !reduceMotion) ? 1 : 0
        GeometryReader { proxy in
            let travel = proxy.size.width * 0.025 * lift
            ZStack {
                BenahLogoPart(part: .coral).fill(Color.benah.logoCoral)
                    .offset(y: -travel)
                BenahLogoPart(part: .teal).fill(Color.benah.logoTeal)
                    .offset(y: travel)
                BenahLogoPart(part: .teal).fill(Color.benah.logoAmber)
                    .mask(BenahLogoPart(part: .coral).fill(.black))
                    .opacity(1 - 0.5 * lift)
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
