// WelcomeView.swift
// Task A2, owner: Sarah. The first account screen (after the onboarding pages, and after
// Sign out). Premium style: full-screen brand navy, three tilted "cards" that show what
// Benah does, one headline, and the two ways in.

import SwiftUI

struct WelcomeView: View {
    let onCreateAccount: () -> Void
    let onLogIn: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardsIn = false

    /// Deep navy in light and dark mode (the welcome screen is always "dark").
    private let background = Color(lightHex: 0x1A2B45, darkHex: 0x0E1A2E)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: Space.s24)

            cards
                .frame(height: 230)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

            Spacer(minLength: Space.s24)

            Text("Money and plans,\nshared with people\nyou trust.")
                .benahFont(.displayLarge)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)

            Text("Jam'iya savings, Lammah gatherings and Qattah bills, in one place.")
                .benahFont(.bodyL)
                .foregroundStyle(Color.benah.textOnBrandMuted)
                .padding(.top, Space.s12)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onCreateAccount) {
                Text("Create account")
                    .benahFont(.button)
                    .foregroundStyle(background)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, Space.s32)

            Button(action: onLogIn) {
                Text("I already have an account")
                    .benahFont(.button)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Space.s4)

            Text("By continuing, you agree to our Terms and Privacy Policy.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textOnBrandMuted.opacity(0.8))
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.top, Space.s4)
        }
        .padding(.horizontal, Space.s24)
        .padding(.bottom, Space.s8)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.3).delay(0.1)) {
                cardsIn = true
            }
        }
    }

    // MARK: - The three cards

    private var cards: some View {
        ZStack {
            FeatureCard(module: .jamiya, detail: "Your turn: March", amount: "BD 1,200")
                .rotationEffect(.degrees(cardsIn ? -9 : 0))
                .offset(x: cardsIn ? -46 : 0, y: cardsIn ? 18 : 30)
            FeatureCard(module: .lammah, detail: "Friday · 8 going", amount: "Majlis")
                .rotationEffect(.degrees(cardsIn ? 7 : 0))
                .offset(x: cardsIn ? 52 : 0, y: cardsIn ? -34 : 30)
            FeatureCard(module: .qattah, detail: "Dinner split 4 ways", amount: "BD 18.500")
                .rotationEffect(.degrees(cardsIn ? -2 : 0))
                .offset(x: cardsIn ? 8 : 0, y: cardsIn ? 64 : 30)
        }
        .opacity(cardsIn ? 1 : 0)
    }
}

/// A small "wallet card" for one feature: icon + name on top, detail and a big value below.
private struct FeatureCard: View {
    let module: Module
    let detail: String
    let amount: String

    private var fill: Color {
        switch module {
        case .jamiya: Color.benah.jamiyaSolid
        case .lammah: Color.benah.lammahSolid
        case .qattah: Color.benah.qattahSolid
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                BenahIconView(module.icon, size: 16)
                Text(module.displayName).benahFont(.labelM)
            }
            Spacer()
            Text(detail)
                .benahFont(.caption)
                .opacity(0.85)
            Text(amount)
                .benahFont(.amountM)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: 190, height: 116, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
    }
}

#Preview {
    WelcomeView(onCreateAccount: {}, onLogIn: {})
}
