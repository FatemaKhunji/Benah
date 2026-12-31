// SplashView.swift
// Task A1 (Splash & onboarding), owner: Sarah.
// Figma: "00 · Launch & onboarding" → Splash-Logo.
//
// The iPhone first shows the system launch screen (task F5, required by the brief):
// a still Benah mark, 120 pt, in the middle of the screen. This view STARTS from that
// exact picture, so there is no jump, and then brings the mark to life:
//
//   0.10 s  the coral and teal panes pop apart        ("ta": first small hit, Jam'iya)
//   0.38 s  they snap back together, a little bigger  ("ta": second hit, Lammah + light tap)
//   0.55 s  the overlap shines purple, coins pop out   (third note, Qattah)
//   0.80 s  the mark rises and "Benah · بينّه" appears ("DUM": the big boom, all together)
//   1.15 s  the coins drop away
//
// "Where shares overlap, everything stays visible": the pieces come apart and join
// again, like people pooling together.
// Reduce Motion: no movement, the finished splash appears at once (sound still plays).
// The sound follows the iPhone's silent switch (see SplashSound).

import AVFoundation
import SwiftUI

struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Start values = the launch screen: whole mark, 120 pt, centred, no name.
    @State private var markScale: CGFloat = SplashView.launchSize / SplashView.finalSize
    @State private var markOffsetY: CGFloat = 0
    @State private var panesApart: CGFloat = 0       // 0 = together, 1 = apart
    @State private var overlapOpacity: Double = 1
    @State private var coinsOut = false
    @State private var coinsFalling = false
    @State private var showName = false
    @State private var snapCount = 0                 // drives the haptic tap
    @State private var start = Date.now              // when the splash appeared

    /// The launch image is 120 pt; the finished splash mark is 160 pt (Figma Splash-Logo).
    private static let launchSize: CGFloat = 120
    private static let finalSize: CGFloat = 160
    /// Mark 160 + gap 22 + name 80 = 262 tall; centring that puts the mark 51 pt up.
    private static let finalMarkOffset: CGFloat = -51
    private static let nameOffset: CGFloat = 91

    var body: some View {
        ZStack {
            mark
                .frame(width: Self.finalSize, height: Self.finalSize)
                .overlay { coins }
                .scaleEffect(markScale)
                .offset(y: markOffsetY)

            VStack(spacing: 2) {
                Text("Benah").benahFont(.displayLarge)
                Text("بينّه").benahFont(.arTitle)
            }
            .foregroundStyle(Color.benah.logoStem) // navy on light, cream on dark (like the B)
            .opacity(showName ? 1 : 0)
            .offset(y: Self.nameOffset + (showName ? 0 : 12))
        }
        // Centred in the safe area, exactly like the launch image.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .sensoryFeedback(.impact(weight: .light), trigger: snapCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Benah")
        .task { await play() }
    }

    // MARK: - The mark, in pieces

    private var mark: some View {
        let c = Color.benah
        let travel = Self.finalSize * 0.07 * panesApart
        return ZStack {
            BenahLogoPart(part: .coral)
                .fill(c.logoCoral)
                .offset(x: travel * 0.5, y: -travel)
                .rotationEffect(.degrees(-6 * panesApart))
            BenahLogoPart(part: .teal)
                .fill(c.logoTeal)
                .offset(x: travel * 0.5, y: travel)
                .rotationEffect(.degrees(5 * panesApart))
            // Purple = the part of the teal pane that sits on the coral pane.
            BenahLogoPart(part: .teal)
                .fill(c.logoPurple)
                .mask(BenahLogoPart(part: .coral).fill(.black))
                .opacity(overlapOpacity)
            BenahLogoPart(part: .stem)
                .fill(c.logoStem)
        }
    }

    /// Four gold coins that burst out of the top of the mark, spin, then drop away.
    private var coins: some View {
        ZStack {
            coin(size: 22, x: 64, y: -78, delay: 0)
            coin(size: 16, x: -58, y: -88, delay: 0.05)
            coin(size: 18, x: 92, y: -32, delay: 0.09)
            coin(size: 14, x: -16, y: -112, delay: 0.13)
        }
        .allowsHitTesting(false)
    }

    private func coin(size: CGFloat, x: CGFloat, y: CGFloat, delay: Double) -> some View {
        CoinShape(size: size)
            .rotation3DEffect(.degrees(coinsOut ? 720 : 0), axis: (x: 0, y: 1, z: 0))
            .scaleEffect(coinsOut ? 1 : 0.3)
            .opacity(coinsOut && !coinsFalling ? 1 : 0)
            .offset(x: coinsOut ? x : 0,
                    y: coinsFalling ? y + 60 : (coinsOut ? y : -20))
            .animation(.spring(duration: 0.5, bounce: 0.35).delay(delay), value: coinsOut)
            .animation(.easeIn(duration: 0.35).delay(delay / 2), value: coinsFalling)
    }

    // MARK: - Timeline

    private func play() async {
        SplashSound.play()

        guard !reduceMotion else {
            markScale = 1
            markOffsetY = Self.finalMarkOffset
            showName = true
            return
        }

        await wait(until: 0.10)
        withAnimation(.easeOut(duration: 0.22)) {
            panesApart = 1
            overlapOpacity = 0
            markScale = 0.9
        }

        await wait(until: 0.38)
        withAnimation(.spring(duration: 0.35, bounce: 0.5)) {
            panesApart = 0
            markScale = 1
        }
        snapCount += 1

        await wait(until: 0.55)
        withAnimation(.easeIn(duration: 0.2)) { overlapOpacity = 1 }
        coinsOut = true

        await wait(until: 0.80)
        withAnimation(.spring(duration: 0.5, bounce: 0.2)) {
            markOffsetY = Self.finalMarkOffset
            showName = true
        }

        await wait(until: 1.15)
        coinsFalling = true
    }

    /// Sleeps until `seconds` after the splash appeared.
    private func wait(until seconds: Double) async {
        let remaining = seconds - Date.now.timeIntervalSince(start)
        if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
    }
}

// MARK: - Sound

/// Plays Resources/Sounds/splash-tadum.m4a: Benah's "ta-ta-DUM" (an original sound made
/// for the app), timed to the animation above. The echo fades out after the splash.
///
/// 📘 Learning note: the `.ambient` audio category means the sound
///   • stays silent when the iPhone's silent switch is on,
///   • mixes with music the user is already playing instead of stopping it.
/// That's the polite choice for a sound the user didn't ask for.
@MainActor
enum SplashSound {
    private static var player: AVAudioPlayer?

    static func play() {
        guard let url = Bundle.main.url(forResource: "splash-tadum", withExtension: "m4a") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = 0.6
        player?.play()
    }
}

/// A small gold coin: amber face, darker rim, a thin inner ring and a shine.
private struct CoinShape: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color(lightHex: 0xF2A93B, darkHex: 0xF2A93B)) // gold, not a logo colour
            .overlay {
                Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: size * 0.09)
            }
            .overlay {
                Circle()
                    .inset(by: size * 0.22)
                    .strokeBorder(Color.white.opacity(0.55), lineWidth: max(1, size * 0.06))
            }
            .overlay(alignment: .topLeading) {
                Capsule()
                    .fill(Color.white.opacity(0.7))
                    .frame(width: size * 0.14, height: size * 0.32)
                    .rotationEffect(.degrees(35))
                    .offset(x: size * 0.24, y: size * 0.14)
            }
            .frame(width: size, height: size)
    }
}

#Preview("Light") { SplashView() }
#Preview("Dark") { SplashView().preferredColorScheme(.dark) }
