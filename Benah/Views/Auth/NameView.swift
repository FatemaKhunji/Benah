// NameView.swift
// Task A2 (Register), owner: Sarah. The last steps for new users, after their code is
// accepted. One question per screen, with a thin progress bar on top:
//   "What's your name?"   avatar fills in with their initials as they type → Continue
//   "Create a password"   eye button + checklist that ticks green → Create account
// "Change number" (top right) signs out and starts again.
// Replaces the Figma Register form (the mobile number was already given and verified).

import SwiftUI

struct NameView: View {
    @State private var model: NameViewModel
    @Environment(AppSession.self) private var session

    init(userId: String, phone: String, session: AppSession) {
        _model = State(initialValue: NameViewModel(userId: userId, phone: phone, session: session))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.step {
                case .name: nameStep.transition(.move(edge: .leading).combined(with: .opacity))
                case .password: passwordStep.transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.4, bounce: 0.1), value: model.step)
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Top bar: back (password step), progress, Change number

    private var topBar: some View {
        VStack(spacing: Space.s12) {
            HStack {
                if model.step == .password {
                    CircleBackButton { model.backToName() }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
                Spacer()
                Button("Change number") { session.signOut() }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(minHeight: 44)
            }
            ProgressView(value: model.progress)
                .tint(Color.benah.brandNavy)
                .animation(.easeInOut, value: model.progress)
                .accessibilityLabel("Step \(model.step == .name ? 2 : 3) of 3")
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s8)
        .frame(maxWidth: 520)
    }

    // MARK: - Step 1: name

    private var nameStep: some View {
        AuthScaffold(showsBack: false, showsNavBar: false, content: {
            VStack(alignment: .leading, spacing: Space.s16) {
                AvatarView(initials: model.initials, size: .large)
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: model.initials)
                    .accessibilityHidden(true)
                Text("What's your name?")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("So the people in your groups know it's you.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.top, Space.s8)

            VStack(spacing: Space.s20) {
                LineField(label: "First name", placeholder: "Fatima", text: $model.firstName,
                          contentType: .givenName)
                LineField(label: "Surname", placeholder: "Ahmed", text: $model.surname,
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
            .padding(.top, Space.s8)
        }, actions: {
            Button("Continue", action: continueTapped)
                .buttonStyle(.benah(.primary))
        })
    }

    // MARK: - Step 2: password

    private var passwordStep: some View {
        AuthScaffold(showsBack: false, showsNavBar: false, content: {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Create a password")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("You'll use it to log in if a text message doesn't arrive.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.top, Space.s8)

            PasswordField(label: "Password", text: $model.password, error: model.passwordError,
                          showsRules: true, contentType: .newPassword)
                .submitLabel(.done)
                .onSubmit(createAccount)
                .padding(.top, Space.s8)
        }, actions: {
            Button(action: createAccount) {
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
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)
            TextField(placeholder, text: $text)
                .benahFont(.bodyL)
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                .textContentType(contentType)
                .keyboardType(keyboard)
                .padding(.vertical, 6)
                .accessibilityLabel(label)
            Rectangle()
                .fill(error == nil ? Color.benah.borderStrong : Color.benah.danger)
                .frame(height: error == nil ? 1 : 2)
            if let error {
                HStack(alignment: .top, spacing: 6) {
                    BenahIconView(.alert, size: 14)
                    Text(error).benahFont(.caption)
                }
                .foregroundStyle(Color.benah.danger)
                .accessibilityElement(children: .combine)
            } else if let helper {
                Text(helper)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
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

#Preview {
    let session = AppSession(backend: .sample, store: SampleDataStore(),
                             auth: SampleAuthService(remembersSession: false))
    return NavigationStack {
        NameView(userId: "u_36123456", phone: "36123456", session: session)
    }
    .environment(session)
    .environment(ToastCenter())
}
