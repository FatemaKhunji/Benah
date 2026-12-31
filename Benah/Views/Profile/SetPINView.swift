// SetPINView.swift
// Profile → Privacy & security → Benah PIN: the person picks 4 or 6 digits, types the PIN,
// then types it again to be sure. Changing a PIN asks for the current one first, or for the
// account's password after "Forgot PIN?". Saved on this phone only.
//
// 📘 Learning note: a screen with steps
// One `step` value decides what the screen shows: the current PIN (when changing), the
// length, the new PIN, the new PIN again. When the second typing matches the first, we save.

import SwiftUI

struct SetPINView: View {
    /// True when opened from "turn on App lock" with no PIN yet: the lock turns on once the PIN is saved.
    var turnsOnLock = false
    /// A line shown above the length choice (used on a new phone).
    var intro: String? = nil
    /// Called after the PIN is saved.
    var onSaved: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    private enum Step { case current, forgot, length, enter, confirm }
    @State private var step: Step = .length
    @State private var started = false
    @State private var length = 4
    @State private var first = ""
    @State private var problem: String?
    @State private var counting = false

    private var uid: String { session.userId ?? "" }

    var body: some View {
        VStack(spacing: Space.s24) {
            switch step {
            case .current:
                PINPadView(length: BenahPIN.length(for: uid), title: "Enter your current PIN",
                           message: problem, isError: problem != nil) { checkCurrent($0) }
                Button("Forgot PIN?") { step = .forgot }
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            case .forgot:
                // The old PIN keeps working until the new one is saved.
                ForgotPINView(onBack: { step = .current }) {
                    BenahPIN.clearTries(for: uid)
                    problem = nil
                    step = .length
                }
            case .length:
                lengthPicker
            case .enter:
                PINPadView(length: length, title: "Choose a PIN",
                           message: problem ?? "You will use it to open Benah.",
                           isError: problem != nil) { entered in
                    first = entered
                    problem = nil
                    step = .confirm
                }
            case .confirm:
                PINPadView(length: length, title: "Type it again") { entered in
                    if entered == first {
                        BenahPIN.set(entered, for: uid)
                        onSaved?()
                        if turnsOnLock { Task { await session.setAppLock(true) } }
                        dismiss()
                    } else {
                        problem = "The PINs didn't match. Try again."
                        first = ""
                        step = .enter
                    }
                }
            }
            if step != .forgot { Spacer() }
        }
        // ForgotPINView has its own margins.
        .padding(step == .forgot ? 0 : Space.s20)
        .padding(.top, step == .forgot ? 0 : Space.s24)
        .frame(maxWidth: .infinity)
        .benahScreenBackground()
        .navigationTitle("Benah PIN")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.easeInOut(duration: 0.2), value: step)
        .onAppear {
            guard !started else { return }
            started = true
            if BenahPIN.hasPIN(for: uid) { step = .current }
        }
    }

    private func checkCurrent(_ entered: String) {
        if BenahPIN.check(entered, for: uid) {
            problem = nil
            step = .length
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
    
    private var lengthPicker: some View {
        VStack(spacing: Space.s20) {
            Text("How long should your PIN be?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            if let intro {
                Text(intro)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)
            }
            Picker("PIN length", selection: $length) {
                Text("4 digits").tag(4)
                Text("6 digits").tag(6)
            }
            .pickerStyle(.segmented)
            Text("A 6-digit PIN is harder to guess.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Button("Continue") { step = .enter }
                .buttonStyle(.benah(.primary))
        }
    }
}
