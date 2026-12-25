// AccountDeactivatedView.swift
// Task X3 (Sarah Aljannusani): what a member sees after an administrator deactivated
// their account. Nothing else in the app opens until an admin reactivates it.
//
//   ┌──────────────────────────────────┐
//   │            [ shield ]            │
//   │   Your account is deactivated    │
//   │  You can't use Benah until an    │
//   │  administrator reactivates it.   │
//   │  ┌ Reason ────────────────────┐  │  ← only when the admin wrote one
//   │  │ Fake groups                │  │
//   │  └────────────────────────────┘  │
//   │          [  Sign out  ]          │
//   └──────────────────────────────────┘
//
// RootView follows the profile live (AppSession.watchProfile), so when an admin
// reactivates the account this screen goes away by itself and Home opens.
// Restrict (X3) is the lighter option: a restricted member still uses their groups.

import SwiftUI

struct AccountDeactivatedView: View {
    @Environment(AppSession.self) private var session
    @State private var isSigningOut = false

    private var note: String? {
        guard let note = session.currentUser?.deactivationNote, !note.isEmpty else { return nil }
        return note
    }

    var body: some View {
        VStack(spacing: Space.s24) {
            Spacer()

            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.benah.dangerTint)
                .frame(width: 80, height: 80)
                .overlay {
                    BenahIconView(.shield, size: 36)
                        .foregroundStyle(Color.benah.danger)
                }
                .accessibilityHidden(true)

            VStack(spacing: Space.s8) {
                Text("Your account is deactivated")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("You can't use Benah until an administrator reactivates your account. Your groups and payments are kept.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)

            if let note {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Reason")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    Text(note)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
            }

            Spacer()

            Text("Think this is a mistake? Contact the Benah team.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)

            Button {
                Task {
                    isSigningOut = true
                    await session.signOut()
                    isSigningOut = false
                }
            } label: {
                if isSigningOut { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Sign out") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isSigningOut)
        }
        .padding(Space.s24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
    }
}
