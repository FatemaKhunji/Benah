// ConfirmPINSheet.swift
// Asks for the Benah PIN before App lock is turned on again or turned off. A wrong PIN is
// counted like on the lock screen, and 5 wrong tries pause it for a minute. It opens as a
// full page, like setting or changing the PIN; the back button cancels.
//
// 📘 Learning note: reusing one screen
// Turning the lock on again and turning it off both need the same check, so they share this
// screen and only differ in the title and in what happens once the PIN is right.

import SwiftUI

struct ConfirmPINSheet: View {
    let title: String
    let note: String?
    let onConfirmed: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @State private var counting = false

    private var uid: String { session.userId ?? "" }

    var body: some View {
        VStack(spacing: Space.s24) {
            PINPadView(length: BenahPIN.length(for: uid), title: title,
                       message: problem ?? note, isError: problem != nil) { check($0) }
            Spacer()
        }
        .padding(Space.s20)
        .padding(.top, Space.s24)
        .frame(maxWidth: .infinity)
        .benahScreenBackground()
        .navigationTitle("Benah PIN")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func check(_ pin: String) {
        if BenahPIN.check(pin, for: uid) {
            dismiss()
            onConfirmed()
            return
        }
        if BenahPIN.pausedMessage(for: uid) != nil {
            countDown()
        } else {
            let left = BenahPIN.triesLeft(for: uid)
            problem = "Wrong PIN. \(left) \(left == 1 ? "try" : "tries") left."
        }
    }

    /// Shows the time left while the PIN is paused, and clears the message when it ends.
    private func countDown() {
        guard !counting else { return }
        counting = true
        Task {
            while let message = BenahPIN.pausedMessage(for: uid) {
                problem = message
                try? await Task.sleep(for: .seconds(1))
            }
            problem = nil
            counting = false
        }
    }
}
