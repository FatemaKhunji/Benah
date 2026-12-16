// PasswordField.swift
// Tasks A2/A3, owner: Sarah. A boxed password field (same style as LineField)
// with a show/hide eye button and, when creating a password, a live checklist of the
// rules that ticks green as they are met.

import SwiftUI

struct PasswordField: View {
    let label: String
    @Binding var text: String
    var error: String? = nil
    /// Show the rules checklist (creating or changing a password).
    var showsRules: Bool = false
    /// .newPassword lets iOS suggest a strong password and save it to Passwords.
    var contentType: UITextContentType = .password
    var placeholder: String = "Enter password"

    @State private var isVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AuthBoxField(label: label, error: error) {
                HStack(spacing: Space.s8) {
                    Group {
                        if isVisible {
                            TextField(placeholder, text: $text)
                        } else {
                            SecureField(placeholder, text: $text)
                        }
                    }
                    .benahFont(.bodyL)
                    .foregroundStyle(Color.benah.textPrimary)
                    .tint(Color.benah.brandNavy)
                    .textContentType(contentType)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(label)

                    Button { isVisible.toggle() } label: {
                        BenahIconView(.eye, size: 18)
                            .foregroundStyle(isVisible ? Color.benah.brandNavy : Color.benah.textTertiary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isVisible ? "Hide password" : "Show password")
                }
            }

            if showsRules {
                VStack(alignment: .leading, spacing: 4) {
                    rule("At least \(PasswordRules.minimumLength) characters", met: PasswordRules.hasLength(text))
                    rule("A capital letter", met: PasswordRules.hasUppercase(text))
                    rule("A number", met: PasswordRules.hasNumber(text))
                }
                .padding(.top, 2)
                .animation(.easeOut(duration: 0.2), value: text)
            }
        }
    }

    private func rule(_ title: String, met: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: met ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(met ? Color.benah.success : Color.benah.textTertiary)
            Text(title)
                .benahFont(.caption)
                .foregroundStyle(met ? Color.benah.textPrimary : Color.benah.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(met ? "Done" : "Not yet")
    }
}

#Preview {
    @Previewable @State var password = "benah2"
    PasswordField(label: "Create a password", text: $password, showsRules: true, contentType: .newPassword)
        .padding()
}
