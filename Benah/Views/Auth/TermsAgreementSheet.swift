// TermsAgreementSheet.swift
// Shown when someone taps Create account: the full terms, numbered, with a tick box at the end
// ("I have read and agree to Benah's Terms of Use") and a Continue button at the bottom. Continue
// stays grey until the box is ticked, then creates the account. Closing the sheet creates nothing.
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

    var body: some View {
        NavigationStack {
            TermsView(agreed: $agreed)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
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
        }
    }
}
