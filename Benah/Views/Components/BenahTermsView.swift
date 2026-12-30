// BenahTermsView.swift
// Benah's terms as a sheet, shown at sign-up ("By creating an account, you agree to Benah's terms").
// It shows the same page as Profile → Terms of use (`TermsView`), so there is only one text to keep up to date.
//
// 📘 Learning note: one source of truth
// The words live in `TermsView.sections`. This sheet only wraps that screen with a Done button,
// so the sign-up terms and the Profile terms can never say different things.

import SwiftUI

struct BenahTermsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TermsView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}
