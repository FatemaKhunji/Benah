// SplashView.swift
// Task A1 (Splash & onboarding), owner: Sarah.
// Figma: "00 · Launch & onboarding" → Splash-Start (empty) → Splash-Logo.
//
// The app opens on the system launch screen (task F5), then this view builds the
// Benah mark piece by piece and fades "Benah · بينّه" in, while AppSession checks
// who is signed in.
//
// The animation tells the brand story from the Figma logo notes:
//   1. the navy stem grows up      (the trusted base)
//   2. the coral pane drops in     (one share)
//   3. the teal pane rises in      (another share)
//   4. their overlap turns amber   ("where shares overlap, everything stays visible")
//   5. the name fades up
// With Reduce Motion on, everything simply appears.

import SwiftUI

struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showStem = false
    @State private var showCoral = false
    @State private var showTeal = false
    @State private var showOverlap = false
    @State private var showName = false

    /// The Figma mark frame is 160 pt tall; BenahLogo draws the same mark in its box.
    private let logoSize: CGFloat = 160

    var body: some View {
        VStack(spacing: 22) {
            animatedMark
                .frame(width: logoSize, height: logoSize)

            VStack(spacing: 2) {
                Text("Benah").benahFont(.displayLarge)
                Text("بينّه").benahFont(.arTitle)
            }
            .foregroundStyle(Color.benah.brandNavy)
            .opacity(showName ? 1 : 0)
            .offset(y: showName ? 0 : 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Benah")
        .onAppear(perform: play)
    }

    private var animatedMark: some View {
        let c = Color.benah
        let travel = logoSize * 0.15
        return ZStack {
            BenahLogoPart(part: .coral)
                .fill(c.logoCoral)
                .offset(y: showCoral ? 0 : -travel)
                .opacity(showCoral ? 1 : 0)

            BenahLogoPart(part: .teal)
                .fill(c.logoTeal)
                .offset(y: showTeal ? 0 : travel)
                .opacity(showTeal ? 1 : 0)

            // Amber = the part of the teal pane that sits on the coral pane.
            BenahLogoPart(part: .teal)
                .fill(c.logoAmber)
                .mask(BenahLogoPart(part: .coral).fill(.black))
                .opacity(showOverlap ? 1 : 0)

            // Grows from its own bottom edge (y = 258 in the 300 pt logo box).
            BenahLogoPart(part: .stem)
                .fill(c.logoStem)
                .scaleEffect(x: 1, y: showStem ? 1 : 0.01, anchor: UnitPoint(x: 0.5, y: 258 / 300))
        }
    }

    private func play() {
        guard !reduceMotion else {
            showStem = true; showCoral = true; showTeal = true
            showOverlap = true; showName = true
            return
        }
        withAnimation(.easeOut(duration: 0.35)) { showStem = true }
        withAnimation(.spring(duration: 0.55, bounce: 0.35).delay(0.15)) { showCoral = true }
        withAnimation(.spring(duration: 0.55, bounce: 0.35).delay(0.30)) { showTeal = true }
        withAnimation(.easeIn(duration: 0.25).delay(0.70)) { showOverlap = true }
        withAnimation(.easeOut(duration: 0.40).delay(0.85)) { showName = true }
    }
}

#Preview("Light") { SplashView() }
#Preview("Dark") { SplashView().preferredColorScheme(.dark) }
