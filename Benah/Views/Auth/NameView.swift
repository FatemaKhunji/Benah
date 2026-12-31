// NameView.swift
// Task A2 (Register), owner: Sarah. The last steps for new users, after their code is
// accepted. One question per screen, laid out exactly like Log in:
//   "What's your name?"   boxed fields → Continue
//   "Create a password"   boxed password + checklist that ticks green → Create account
// Back on the first step signs out and starts again.
// Replaces the Figma Register form (the mobile number was already given and verified).

import SwiftUI

struct NameView: View {
    @State private var model: NameViewModel
    @State private var showTerms = false
    @Environment(AppSession.self) private var session

    init(userId: String, phone: String, session: AppSession) {
        _model = State(initialValue: NameViewModel(userId: userId, phone: phone, session: session))
    }

    var body: some View {
        Group {
            switch model.step {
            case .name: nameStep.transition(.move(edge: .leading).combined(with: .opacity))
            case .password: passwordStep.transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.1), value: model.step)
        .sheet(item: Binding(get: { model.newCodeRequest.map(NewCode.init) },
                             set: { if $0 == nil { model.newCodeRequest = nil } })) { item in
            NavigationStack {
                VerificationCodeView(request: item.request, session: session) { _ in
                    Task { await model.newCodeAccepted() }
                }
            }
        }
    }

    /// The new code request, for .sheet(item:).
    private struct NewCode: Identifiable {
        let request: VerificationRequest
        var id: String { request.verificationId }
    }

    private func changeNumber() { Task { await session.signOut() } }

    // MARK: - Step 1: name

    private var nameStep: some View {
        AuthScaffold(onBack: changeNumber, content: {
            AuthTitle(title: "What's your name?", subtitle: "So the people in your groups know it's you.")
                .padding(.top, Space.s8)

            VStack(spacing: Space.s20) {
                LineField(label: "First name", placeholder: "Your first name", text: $model.firstName,
                          contentType: .givenName)
                LineField(label: "Surname", placeholder: "Your surname", text: $model.surname,
                          error: model.nameError, contentType: .familyName)
                LineField(label: "Email (optional)", placeholder: "name@example.com", text: $model.email,
                          error: model.emailError,
                          helper: "Add it to log in with your email too. We'll send you a link to confirm it.",
                          contentType: .emailAddress, keyboard: .emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.continue)
                    .onSubmit(continueTapped)
            }

        }, actions: {
            Button("Continue", action: continueTapped)
                .buttonStyle(.benah(.primary))
        })
    }

    // MARK: - Step 2: password

    private var passwordStep: some View {
        AuthScaffold(onBack: { model.backToName() }, content: {
            AuthTitle(title: "Create a password",
                      subtitle: "You'll use it to log in if a text message doesn't arrive.")
                .padding(.top, Space.s8)

            PasswordField(label: "Password", text: $model.password, error: model.passwordError,
                          showsRules: true, contentType: .newPassword)
                .submitLabel(.done)
                .onSubmit(startCreate)
        }, actions: {
            // A new code, without going back and losing the name and password.
            if model.needsNewCode {
                Button {
                    Task { await model.sendNewCode() }
                } label: {
                    if model.isSendingCode { ProgressView() } else { Text("Send a new code") }
                }
                .buttonStyle(.benah(.secondary))
                .disabled(model.isSendingCode)
            }
            // Members know from the start how Benah keeps groups safe (tutor feedback).
            Text("By creating an account, you agree to Benah's terms.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            .sheet(isPresented: $showTerms) {
                // Continue (after the tick box) creates the account; closing the sheet keeps the form as it is.
                TermsAgreementSheet(onContinue: createAccount)
            }
            Button(action: startCreate) {
                if model.isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Create account") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSaving)
            .opacity(model.isPasswordValid ? 1 : 0.5)        // the checklist shows what's missing
        })
    }

    private func continueTapped() {
        _ = model.continueFromName()
    }

    /// With a valid password, the terms come first. Otherwise this shows what is missing, as before.
    private func startCreate() {
        if model.isPasswordValid && !model.isSaving { showTerms = true } else { createAccount() }
    }

    private func createAccount() {
        Task { await model.createAccount() }
    }
}

/// A calm, box-free text field: small label, text on a single line underneath.
/// Error = red line + alert icon + message (never colour alone).
struct LineField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var error: String? = nil
    var helper: String? = nil
    var contentType: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default

    var body: some View {
        AuthBoxField(label: label, error: error, helper: helper) {
            TextField(placeholder, text: $text)
                .benahFont(.bodyL)
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                .textContentType(contentType)
                .keyboardType(keyboard)
                .accessibilityLabel(label)
        }
    }
}

/// "Please fix 2 fields / Check the highlighted details below." banner (Figma
/// Register-ValidationErrors). Red tint, alert icon and words: never colour alone.
struct FormErrorBanner: View {
    var title: String
    var message: String?

    init(count: Int) {
        title = count == 1 ? "Please fix 1 field" : "Please fix \(count) fields"
        message = "Check the highlighted details below."
    }

    init(title: String, message: String?) {
        self.title = title
        self.message = message
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            BenahIconView(.alert, size: 18)
                .foregroundStyle(Color.benah.danger)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.danger)
                if let message {
                    Text(message)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textPrimary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s16)
        .background(Color.benah.dangerTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
