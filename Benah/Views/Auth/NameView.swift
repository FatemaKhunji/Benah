// NameView.swift
// Task A2 (Register), owner: Sarah. "Nice to meet you": shown once, to new users only,
// right after their code is accepted. Name, optional email and a password (the backup
// way to log in). The avatar fills in with their initials as they type.
// Replaces the Figma Register form (the mobile number was already given and verified).

import SwiftUI

struct NameView: View {
    @State private var model: NameViewModel
    @Environment(AppSession.self) private var session

    init(userId: String, phone: String, session: AppSession) {
        _model = State(initialValue: NameViewModel(userId: userId, phone: phone, session: session))
    }

    var body: some View {
        AuthScaffold(showsBack: false, content: {
            VStack(spacing: Space.s12) {
                AvatarView(initials: model.initials, size: .large)
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: model.initials)
                    .accessibilityHidden(true)
                Text("Nice to meet you")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(PhoneFormat.display(model.phone)) is verified. What should your groups call you?")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.s16)

            if let message = model.generalError {
                FormErrorBanner(title: message, message: nil)
            } else if model.errorCount > 1 {
                FormErrorBanner(count: model.errorCount)
            }

            VStack(spacing: Space.s16) {
                LineField(label: "First name", placeholder: "Fatima", text: $model.firstName,
                          error: model.firstNameError, contentType: .givenName)
                LineField(label: "Surname", placeholder: "Ahmed", text: $model.surname,
                          error: model.surnameError, contentType: .familyName)
                LineField(label: "Email (optional)", placeholder: "name@example.com", text: $model.email,
                          error: model.emailError, helper: "For receipts and updates.",
                          contentType: .emailAddress, keyboard: .emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                PasswordField(label: "Create a password", text: $model.password,
                              error: model.passwordError, showsRules: true, contentType: .newPassword)
                    .submitLabel(.done)
                    .onSubmit(save)
                Text("Use it to log in if a text message doesn't arrive.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(.easeOut(duration: 0.2), value: model.errorCount)

            AuthLink(title: "Not your number? Start again") { session.signOut() }
                .frame(maxWidth: .infinity)
        }, actions: {
            Button(action: save) {
                if model.isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Start using Benah") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isSaving)
        })
    }

    private func save() {
        Task { await model.saveTapped() }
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
