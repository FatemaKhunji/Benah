// PhoneEntryView.swift
// Tasks A2/A3, owner: Sarah. "What's your mobile number?" before an SMS code
// (create account, log in with a code, reset password).
// Premium style: big headline, the number typed in large digits with no box,
// a +973 pill, and the Continue button riding just above the keyboard.

import SwiftUI

struct PhoneEntryView: View {
    let onNext: (AuthRoute) -> Void

    @State private var model: PhoneEntryViewModel
    @FocusState private var isFocused: Bool

    init(purpose: CodePurpose, prefill: String? = nil, auth: AuthService, store: DataStore? = nil,
         onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: PhoneEntryViewModel(purpose: purpose, prefill: prefill,
                                                         auth: auth, store: store))
    }

    var body: some View {
        AuthScaffold(trailing: { EmptyView() }, content: {
            Text(model.title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Space.s8)

            AuthBoxField(label: "Mobile number", error: model.error, helper: model.hint) {
                HStack(spacing: Space.s8) {
                    Text("🇧🇭 +973")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityLabel("Bahrain, plus 9 7 3")
                    TextField("3XXX XXXX", text: $model.phone)
                        .benahFont(.bodyL)
                        .foregroundStyle(Color.benah.textPrimary)
                        .tint(Color.benah.brandNavy)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .focused($isFocused)
                        .accessibilityLabel("Mobile number")
                }
            }
            .padding(.top, Space.s12)
        }, actions: {
            Button(action: next) {
                if model.isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Continue") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSending)
        })
        .onAppear { isFocused = true }
    }


    private func next() {
        Task {
            if let route = await model.continueTapped() { onNext(route) }
        }
    }
}
