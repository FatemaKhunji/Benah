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

    init(purpose: CodePurpose, prefill: String? = nil, auth: AuthService,
         onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: PhoneEntryViewModel(purpose: purpose, prefill: prefill, auth: auth))
    }

    var body: some View {
        AuthScaffold(trailing: { ArabicLanguageLink() }, content: {
            Text(model.title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Space.s8)

            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    Text("🇧🇭 +973")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                        .padding(.horizontal, Space.s12)
                        .frame(height: 36)
                        .background(Color.benah.bgSurface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.benah.borderDefault))
                        .accessibilityLabel("Bahrain, plus 9 7 3")

                    TextField("3XXX XXXX", text: $model.phone)
                        .benahFont(.amountL)
                        .foregroundStyle(Color.benah.textPrimary)
                        .tint(Color.benah.brandNavy)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .focused($isFocused)
                        .accessibilityLabel("Mobile number")
                }

                Rectangle()
                    .fill(model.error == nil ? Color.benah.borderStrong : Color.benah.danger)
                    .frame(height: model.error == nil ? 1 : 2)

                if let error = model.error {
                    HStack(alignment: .top, spacing: 6) {
                        BenahIconView(.alert, size: 14)
                        Text(error).benahFont(.caption)
                    }
                    .foregroundStyle(Color.benah.danger)
                    .accessibilityElement(children: .combine)
                } else {
                    Text(model.hint)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.top, Space.s12)

            #if DEBUG
            testAccounts
            #endif
        }, actions: {
            Button(action: next) {
                if model.isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Continue") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSending)
        })
        .onAppear { isFocused = true }
    }

    #if DEBUG
    /// Figma "Test account" chips. DEBUG builds only (what you run from Xcode).
    private var testAccounts: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack(spacing: Space.s8) {
                Text("Test account:")
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.textSecondary)
                ForEach(TestAccount.all) { account in
                    BenahChip(account.name, isSelected: model.isSelected(account)) {
                        model.choose(account)
                    }
                }
            }
            Text("Khalid is an admin demo account. Hidden in the real app.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
        }
        .padding(.top, Space.s16)
    }
    #endif

    private func next() {
        Task {
            if let route = await model.continueTapped() { onNext(route) }
        }
    }
}

#Preview {
    NavigationStack {
        PhoneEntryView(purpose: .createAccount, auth: SampleAuthService(remembersSession: false),
                       onNext: { _ in })
    }
    .environment(ToastCenter())
}
