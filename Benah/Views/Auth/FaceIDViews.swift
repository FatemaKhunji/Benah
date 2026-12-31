// FaceIDViews.swift
// Task A4 (Session), owner: Sarah.
//   FaceIDSetupView: "Log in with Face ID next time?", asked once per phone after a
//                    password log in or sign-up. Face ID is then offered on the log-in
//                    screen (LogInView). Opening the app while logged in never asks.
// Settings for this (turn Face ID on/off) belong in Profile & settings (task A5):
// they are the @AppStorage keys "faceIDEnabled" and "faceIDAsked".

import SwiftUI

struct FaceIDSetupView: View {
    let onDone: (_ enabled: Bool) -> Void

    @State private var isWorking = false
    private let kind = BiometricService.available

    var body: some View {
        AuthScaffold(showsBack: false, content: {
            VStack(spacing: Space.s16) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 112, height: 112)
                    .background(Color.benah.brandNavyTint, in: Circle())
                    .accessibilityHidden(true)
                Text("Log in with \(kind.name)?")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Next time you log in, just look at your phone instead of typing your password.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 460)
        }, actions: {
            Button {
                isWorking = true
                Task {
                    // Asking once now also shows iOS's own permission message.
                    let ok = await BiometricService.authenticate(reason: "Turn on \(kind.name) for Benah.")
                    isWorking = false
                    onDone(ok)
                }
            } label: {
                if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Turn on \(kind.name)") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isWorking)

            Button("Not now") { onDone(false) }
                .buttonStyle(.benah(.tertiary))
        })
    }
}

#Preview("Setup") { FaceIDSetupView(onDone: { _ in }) }
