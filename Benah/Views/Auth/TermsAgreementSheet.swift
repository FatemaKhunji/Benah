// TermsAgreementSheet.swift
// Shown when someone taps Create account: the full terms, numbered, with a tick box at the end
// ("I have read and agree to Benah's Terms of Use") and a Continue button at the bottom. Continue
// stays grey until the box is ticked, then creates the account. Closing with the X before ticking
// shows a message that the terms must be agreed to create an account; nothing is created.
//
// 📘 Learning note: the same text everywhere
// The words come from `TermsView`, the same screen as Profile → Terms of use. This sheet only
// gives it the tick box (`agreed`) and adds the Continue button.

import SwiftUI

struct TermsAgreementSheet: View {
    /// Called when the person taps Continue.
    let onContinue: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var agreed = false
    @State private var showNeedAgree = false

    var body: some View {
        NavigationStack {
            TermsView(agreed: $agreed)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { if agreed { dismiss() } else { showNeedAgree = true } } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Button {
                        dismiss()
                        onContinue()
                    } label: {
                        Text("Continue")
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(!agreed)
                    .opacity(agreed ? 1 : 0.4)
                    .padding(Space.s20)
                    .background(.bar)
                }
                .alert("Agree to the terms", isPresented: $showNeedAgree) {
                    Button("Read the terms", role: .cancel) { }
                    Button("Close", role: .destructive) { dismiss() }
                } message: {
                    Text("You need to agree to Benah's Terms of Use to create an account.")
                }
        }
    }
}
