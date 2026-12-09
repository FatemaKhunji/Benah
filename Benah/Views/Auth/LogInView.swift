// LogInView.swift
// Task A3 (Log in), owner: Sarah. "Welcome back": mobile number (or email) + password, with
// "Forgot password?" and "Log in with a code instead" (SMS) as the ways out.

import SwiftUI

struct LogInView: View {
    let onNext: (AuthRoute) -> Void

    @State private var model: LogInViewModel
    @FocusState private var focus: Field?

    private enum Field { case phone, email }

    init(session: AppSession, onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: LogInViewModel(session: session))
    }

    var body: some View {
        AuthScaffold(trailing: { EmptyView() }, content: {
            AuthTitle(title: "Welcome back",
                      subtitle: model.method == .phone ? "Log in with your mobile number and password."
                                                       : "Log in with your email and password.")
                .padding(.top, Space.s8)

            VStack(alignment: .leading, spacing: Space.s8) {
                if model.method == .phone { phoneField } else { emailField }
                AuthLink(title: model.method == .phone ? "Use email instead" : "Use mobile number instead") {
                    model.toggleMethod()
                    focus = model.method == .phone ? .phone : .email
                }
            }

            VStack(alignment: .trailing, spacing: Space.s4) {
                PasswordField(label: "Password", text: $model.password, error: model.passwordError)
                    .submitLabel(.go)
                    .onSubmit(logIn)
                AuthLink(title: "Forgot password?") {
                    onNext(.phone(.resetPassword, prefill: model.method == .phone ? model.phoneDigits : nil))
                }
            }
        }, actions: {
            Button(action: logIn) {
                if model.isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Log in") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isWorking)

            Button("Log in with a code instead") {
                onNext(.phone(.logIn, prefill: model.method == .phone ? model.phoneDigits : nil))
            }
            .buttonStyle(.benah(.tertiary))
        })
        .onAppear { focus = .phone }
    }

    // MARK: - Fields

    private var phoneField: some View {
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
                    .focused($focus, equals: .phone)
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
    }

    private var emailField: some View {
        LineField(label: "Email", placeholder: "name@example.com", text: $model.email,
                  error: model.phoneError, contentType: .username, keyboard: .emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
    }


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
