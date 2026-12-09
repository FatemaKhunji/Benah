// LogInView.swift
// Task A3 (Log in), owner: Sarah. "Welcome back": mobile number + password, with
// "Forgot password?" and "Log in with a code instead" (SMS) as the ways out.

import SwiftUI

struct LogInView: View {
    let onNext: (AuthRoute) -> Void

    @State private var model: LogInViewModel
    @FocusState private var isPhoneFocused: Bool

    init(session: AppSession, onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: LogInViewModel(session: session))
    }

    var body: some View {
        AuthScaffold(trailing: { ArabicLanguageLink() }, content: {
            AuthTitle(title: "Welcome back", subtitle: "Log in with your mobile number and password.")
                .padding(.top, Space.s8)

            VStack(alignment: .leading, spacing: 6) {
                Text("Mobile number")
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.textSecondary)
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
                        .textContentType(.username)     // lets iOS Passwords pair it with the password
                        .focused($isPhoneFocused)
                        .padding(.vertical, 6)
                        .accessibilityLabel("Mobile number")
                }
                Rectangle()
                    .fill(model.phoneError == nil ? Color.benah.borderStrong : Color.benah.danger)
                    .frame(height: model.phoneError == nil ? 1 : 2)
                if let error = model.phoneError {
                    HStack(alignment: .top, spacing: 6) {
                        BenahIconView(.alert, size: 14)
                        Text(error).benahFont(.caption)
                    }
                    .foregroundStyle(Color.benah.danger)
                }
            }

            VStack(alignment: .trailing, spacing: Space.s4) {
                PasswordField(label: "Password", text: $model.password, error: model.passwordError)
                    .submitLabel(.go)
                    .onSubmit(logIn)
                AuthLink(title: "Forgot password?") {
                    onNext(.phone(.resetPassword, prefill: model.phoneDigits))
                }
            }

            #if DEBUG
            testAccounts
            #endif
        }, actions: {
            Button(action: logIn) {
                if model.isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Log in") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isWorking)

            Button("Log in with a code instead") {
                onNext(.phone(.logIn, prefill: model.phoneDigits))
            }
            .buttonStyle(.benah(.tertiary))
        })
        .onAppear { isPhoneFocused = true }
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
            Text("Fills in the test password (\(SampleAuthService.testPassword)). Hidden in the real app.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
        }
    }
    #endif

    private func logIn() {
        Task { await model.logInTapped() }
    }
}

#Preview {
    let session = AppSession(backend: .sample, store: SampleDataStore(),
                             auth: SampleAuthService(remembersSession: false))
    return NavigationStack { LogInView(session: session, onNext: { _ in }) }
        .environment(session)
        .environment(ToastCenter())
}
