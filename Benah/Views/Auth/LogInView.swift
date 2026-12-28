// LogInView.swift
// Task A3 (Log in), owner: Sarah. "Welcome back": mobile number (or email) + password, with
// "Forgot password?" and a switch between mobile number and email. Same look as sign-up.
// With email, "Forgot your password?" emails a reset link (used by staff, task X1).

import SwiftUI

struct LogInView: View {
    let onNext: (AuthRoute) -> Void

    @State private var model: LogInViewModel
    @FocusState private var focus: Field?
    /// The Face ID prompt opens by itself once, when the screen first appears.
    @State private var askedFaceID = false

    private enum Field { case phone, email }

    init(session: AppSession, prefill: String? = nil, onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: LogInViewModel(session: session, prefill: prefill))
    }

    var body: some View {
        AuthScaffold(trailing: { EmptyView() }, content: {
            AuthTitle(title: "Welcome back",
                      subtitle: model.method == .phone ? "Log in with your mobile number and password."
                                                       : "Log in with your email and password.")
                .padding(.top, Space.s8)

            VStack(spacing: Space.s20) {
                if model.method == .phone { phoneField } else { emailField }
                PasswordField(label: "Password", text: $model.password, error: model.passwordError)
                    .submitLabel(.go)
                    .onSubmit(logIn)
            }

            AuthPillButton(title: "Forgot your password?") {
                if model.method == .phone {
                    onNext(.phone(.resetPassword, prefill: model.phoneDigits))
                } else {
                    Task { await model.emailResetTapped() }
                }
            }
            .padding(.top, Space.s16)

            if let faceIDPhone = model.faceIDPhone {
                faceIDButton(phone: faceIDPhone)
                    .padding(.top, Space.s8)
            }

            if let sentTo = model.resetSentTo {
                Label {
                    Text("If an account uses \(sentTo), we sent it a link to reset the password. Check Spam too.")
                } icon: {
                    BenahIconView(.send, size: 16)
                }
                .benahFont(.caption)
                .foregroundStyle(Color.benah.success)
                .padding(Space.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.successTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }, actions: {
            Button(action: logIn) {
                if model.isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Log in") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isWorking)

            Button(model.method == .phone ? "Log in with email instead" : "Log in with mobile number instead") {
                model.toggleMethod()
                focus = model.method == .phone ? .phone : .email
            }
            .buttonStyle(.benah(.tertiary))
        })
        .onAppear {
            if model.faceIDPhone != nil, !askedFaceID {
                askedFaceID = true
                Task { await model.logInWithFaceID() }
            } else {
                focus = model.phone.isEmpty ? .phone : nil
            }
        }
        .onChange(of: model.needsStrongerPassword) { _, userId in
            if let userId { onNext(.strongerPassword(userId: userId)) }
        }
    }

    private func faceIDButton(phone: String) -> some View {
        let kind = BiometricService.available
        return Button {
            Task { await model.logInWithFaceID() }
        } label: {
            HStack(spacing: Space.s12) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 28))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Log in with \(kind.name)").benahFont(.labelM)
                    Text(PhoneFormat.display(phone))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
            }
            .foregroundStyle(Color.benah.brandNavy)
            .padding(Space.s16)
            .frame(maxWidth: .infinity)
            .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }

    // MARK: - Fields

    private var phoneField: some View {
        AuthBoxField(label: "Mobile number", error: model.phoneError) {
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
                    .accessibilityLabel("Mobile number")
            }
        }
    }

    private var emailField: some View {
        LineField(label: "Email address", placeholder: "Enter your email", text: $model.email,
                  error: model.phoneError, contentType: .username, keyboard: .emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
    }


    private func logIn() {
        Task { await model.logInTapped() }
    }
}
