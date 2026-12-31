// PINSetupGateView.swift
// Shown when App lock is on for the account but this phone has no PIN yet (a new phone).
// The person sets a PIN here, or turns App lock off.
//
// 📘 Learning note: why the PIN is asked again
// The App lock switch is saved with the account, but the PIN stays on each phone, so a new
// phone has to make its own.

import SwiftUI

struct PINSetupGateView: View {
    let onDone: () -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        NavigationStack {
            SetPINView(intro: "App lock is on for your account. Set a PIN for this phone to keep using it.",
                       onSaved: onDone)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Turn off App lock") {
                            Task {
                                await session.setAppLock(false)
                                onDone()
                            }
                        }
                    }
                }
        }
    }
}
