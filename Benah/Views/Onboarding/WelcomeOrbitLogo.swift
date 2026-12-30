// WelcomeOrbitLogo.swift
// Task A2 (Welcome), owner: Sarah.
//
// The Welcome logo: a still Benah B with the three features circling it slowly,
// like members around a group.
//
//              (Jam'iya)
//          ·               ·
//       ·      [ Benah B ]     ·      ← the B never moves
//          ·               ·
//    (Lammah)  · · · · ·  (Qattah)    ← one lap every 18 s, icons stay upright
//
// On arrival the three dots come out of the B one after another, then start circling.
// No sound: the splash already plays Benah's sound, and Welcome is a quiet screen.
//
// 📘 Learning note: `TimelineView(.animation)` redraws on every frame and hands us the
// current date. We turn "seconds since the screen appeared" into an angle, and place
// each dot with cos / sin of that angle. The dots are a third of a circle apart
// (2π / 3), so they are always evenly spread.
//
// Reduce Motion: the dots stay still at the top, bottom-right and bottom-left.
// Battery: at most 30 frames a second, and nothing runs once Welcome is off screen.

import SwiftUI

struct WelcomeOrbitLogo: View {
    /// False before Welcome appears; when it turns true the dots come out of the B.
    var shown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    private static let modules: [Module] = [.jamiya, .qattah, .lammah]
    /// Seconds for one full lap.
    private static let lapSeconds: Double = 18
    private static let orbitRadius: CGFloat = 112
    private static let dotSize: CGFloat = 46
    private static let logoSize: CGFloat = 140
    /// Room for the orbit plus half a dot on each side.
    private static let boxSize: CGFloat = orbitRadius * 2 + dotSize

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
            ZStack {
                // The faint dotted path the features travel on.
                Circle()
                    .stroke(Color.benah.logoStem.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 6]))
                    .frame(width: Self.orbitRadius * 2, height: Self.orbitRadius * 2)
                    .opacity(shown ? 1 : 0)
                    .animation(entrance(delay: 0.3), value: shown)

                BenahLogo(size: Self.logoSize)
                    .shadow(color: Color.benah.logoStem.opacity(0.12), radius: 20, y: 10)

                ForEach(Array(Self.modules.enumerated()), id: \.offset) { index, module in
                    dot(for: module)
                        .offset(Self.position(of: index, after: elapsed))
                        // Scaling AFTER the offset shrinks each dot towards the middle,
                        // so on arrival they look like they come out of the B.
                        .scaleEffect(shown ? 1 : 0.2)
                        .opacity(shown ? 1 : 0)
                        .animation(entrance(delay: 0.35 + Double(index) * 0.12), value: shown)
                }
            }
            .frame(width: Self.boxSize, height: Self.boxSize)
        }
        .accessibilityHidden(true)   // the "Benah" title below already names the screen
    }

    // MARK: - One feature dot

    private func dot(for module: Module) -> some View {
        ZStack {
            Circle().fill(Color.benah.bgSurface)   // solid base, so the background doesn't show through
            Circle().fill(module.logoTint)
            BenahIconView(module.icon, size: 22)
                .foregroundStyle(module.logoShade)
        }
        .frame(width: Self.dotSize, height: Self.dotSize)
    }

    // MARK: - Movement

    /// Where dot `index` is after `elapsed` seconds: on the circle, a third of a lap from
    /// the others, starting at the top, with a tiny up-and-down float of its own.
    private static func position(of index: Int, after elapsed: TimeInterval) -> CGSize {
        let lap = elapsed / lapSeconds * 2 * .pi
        let angle = lap + Double(index) * 2 * .pi / 3 - .pi / 2
        let float = sin(elapsed * 1.1 + Double(index)) * 3
        return CGSize(width: cos(angle) * orbitRadius,
                      height: sin(angle) * orbitRadius + float)
    }

    /// The arrival spring for one part. Reduce Motion: a quick fade, no delay.
    private func entrance(delay: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.8, bounce: 0.3).delay(delay)
    }
}

#Preview("Light") {
    WelcomeOrbitLogo(shown: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WelcomeAmbientBackground())
}
#Preview("Dark") {
    WelcomeOrbitLogo(shown: true)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WelcomeAmbientBackground())
        .preferredColorScheme(.dark)
}
