// TermsAgreementSheet.swift
// Shown when someone taps Create account: the full terms, with an Agree button at the bottom
// that stays grey until they have scrolled to the very end, and a Disagree button.
// Agree creates the account; Disagree or closing the sheet creates nothing.
//
// 📘 Learning note: the same text everywhere
// The words come from `TermsView`, the same screen as Profile → Terms of use. This sheet only
// adds the Agree button and tells TermsView to report when the end has been reached.

import SwiftUI

struct TermsAgreementSheet: View {
    /// Called when the person taps Agree.
    let onAgree: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var reachedEnd = false

    var body: some View {
        NavigationStack {
            TermsView(reachedEnd: $reachedEnd)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: Space.s8) {
                        if !reachedEnd {
                            Text("Scroll to the end to agree")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        HStack(spacing: Space.s12) {
                            Button {
                                dismiss()
                                toasts.show("You need to agree to the terms to create an account.")
                            } label: {
                                Text("Disagree")
                            }
                            .buttonStyle(.benah(.secondary))
                            Button {
                                dismiss()
                                onAgree()
                            } label: {
                                Text("Agree")
                            }
                            .buttonStyle(.benah(.primary))
                            .disabled(!reachedEnd)
                            .opacity(reachedEnd ? 1 : 0.4)
                        }
                    }
                    .padding(Space.s20)
                    .background(.bar)
                }
        }
        .interactiveDismissDisabled(false)
    }
}
