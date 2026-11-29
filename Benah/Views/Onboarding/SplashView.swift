// SplashView.swift
// Task A1 (Splash & onboarding), owner: Sarah.
// Figma: "00 · Launch & onboarding" → Splash-Start (empty) → Splash-Logo.
//
// The app opens on the system launch screen (task F5), then this view fades the
// Benah mark and "Benah · بينّه" in, while AppSession checks who is signed in.

import SwiftUI

struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Splash-Start has the hero at opacity 0; Splash-Logo at 1.
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 22) {
            // The Figma mark frame is 160 pt tall; BenahLogo draws the same mark in its box.
            BenahLogo(size: 160)
            VStack(spacing: 2) {
                Text("Benah").benahFont(.displayLarge)
                Text("بينّه").benahFont(.arTitle)
            }
            .foregroundStyle(Color.benah.brandNavy)
        }
        .opacity(isVisible ? 1 : 0)
        .scaleEffect(isVisible || reduceMotion ? 1 : 0.96)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Benah")
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) {
                isVisible = true
            }
        }
    }
}

#Preview("Light") { SplashView() }
#Preview("Dark") { SplashView().preferredColorScheme(.dark) }
