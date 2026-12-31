// WelcomeAmbientBackground.swift
// Task A2 (Welcome), owner: Sarah.
//
// The calm "living" background behind the Welcome screen. Soft clouds of the three logo
// colours (coral, teal, purple) drift slowly behind a still Benah mark.
//
// Why so quiet: by the time people reach Welcome they have seen the splash, the puzzle,
// the wave and three animated feature pages. Welcome is where they decide (Sign up or
// Log in), and returning users see it after every sign-out, so it should not loop
// anything that competes with the buttons.
//
//   ┌─────────────────────────────┐
//   │ coral ·      ·       · teal │  ← colour only near the edges and corners
//   │        ·   (Benah B)   ·    │
//   │ ·         Benah  بينّه     · │  ← the middle stays the plain canvas, so the
//   │        Save, plan, split    │    title and buttons keep full contrast
//   │ teal ·      ·      · purple  │
//   └─────────────────────────────┘
//
// 📘 Learning note: `MeshGradient` (iOS 18+) blends colours between the points of a grid.
// Moving the inner points a little, frame by frame, makes the colours drift. The edge
// points only slide ALONG their edge, so the gradient always fills the whole screen.
// `TimelineView(.animation)` gives us a new date on each frame; we turn it into seconds
// and feed it into slow sine waves (a loop of about 20–30 seconds).
//
// Reduce Motion: the clouds stay still (the timeline is paused).
// Battery: at most 30 frames a second, and nothing runs once Welcome is off screen.

import SwiftUI

struct WelcomeAmbientBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let seconds = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            MeshGradient(width: 3, height: 3,
                         points: Self.points(at: seconds),
                         colors: colors,
                         smoothsColors: true)
        }
        .background(WelcomePalette.background)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // MARK: - Points

    /// The 3 × 3 grid, row by row (top, middle, bottom). Each point moves on its own
    /// slow sine wave, so the pattern never visibly repeats.
    private static func points(at t: TimeInterval) -> [SIMD2<Float>] {
        func wave(_ period: Double, _ phase: Double, _ amount: Float) -> Float {
            Float(sin(t * 2 * .pi / period + phase)) * amount
        }
        // Worked out first, so the array below stays simple for the compiler.
        let topX: Float = 0.5 + wave(23, 0.0, 0.18)
        let leftY: Float = 0.5 + wave(29, 1.0, 0.14)
        let centreX: Float = 0.5 + wave(31, 2.0, 0.10)
        let centreY: Float = 0.48 + wave(19, 0.5, 0.08)
        let rightY: Float = 0.5 + wave(26, 3.0, 0.14)
        let bottomX: Float = 0.5 + wave(21, 4.0, 0.18)
        return [
            // top row: corners fixed, middle slides left and right
            SIMD2<Float>(0, 0), SIMD2<Float>(topX, 0), SIMD2<Float>(1, 0),
            // middle row: sides slide up and down, centre drifts in a small loop
            SIMD2<Float>(0, leftY), SIMD2<Float>(centreX, centreY), SIMD2<Float>(1, rightY),
            // bottom row: corners fixed, middle slides left and right
            SIMD2<Float>(0, 1), SIMD2<Float>(bottomX, 1), SIMD2<Float>(1, 1),
        ]
    }

    // MARK: - Colours

    /// Brand colours at low strength, mixed over the Welcome canvas. Dark mode uses a
    /// little more colour so the clouds still show on navy.
    private var colors: [Color] {
        let strength: Double = colorScheme == .dark ? 0.30 : 0.22
        let canvas = WelcomePalette.background
        let coral = Color.benah.logoCoral.opacity(strength)
        let teal = Color.benah.logoTeal.opacity(strength)
        let purple = Color.benah.logoPurple.opacity(strength * 0.8)
        let faintCoral = Color.benah.logoCoral.opacity(strength * 0.45)
        let faintTeal = Color.benah.logoTeal.opacity(strength * 0.45)
        return [
            coral, canvas, teal,             // top: colour behind the logo area
            faintTeal, canvas, faintCoral,   // middle: clear behind the title
            teal, canvas, purple,             // bottom: colour in the corners only
        ]
    }
}

#Preview("Light") { WelcomeAmbientBackground() }
#Preview("Dark") { WelcomeAmbientBackground().preferredColorScheme(.dark) }
