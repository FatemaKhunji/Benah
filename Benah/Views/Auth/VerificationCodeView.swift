// VerificationCodeView.swift
// Tasks A2/A3 (Register, Phone OTP log in), owner: Sarah.
// Figma: OTP-EnterCode and its states (InvalidCode, TooManyAttempts, ExpiredCode,
// DidntGetACode, NewCodeSent). Premium style: six big digits on simple lines (no boxes),
// checked automatically at the 6th digit. A resend countdown, "Didn't get a code?" and
// one big button whose job changes with the state.
//
// 📘 Learning note: how the six boxes work
// There is ONE hidden TextField holding the whole code. The six boxes just draw its
// characters. That way paste, delete and the iPhone's "From Messages" code suggestion
// (`.oneTimeCode`) all work for free.

import SwiftUI

struct VerificationCodeView: View {
    let onNext: (AuthRoute) -> Void

    @State private var model: VerificationCodeViewModel
    @State private var showHelp = false
    @FocusState private var isFieldFocused: Bool
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    init(request: VerificationRequest, session: AppSession, onNext: @escaping (AuthRoute) -> Void) {
        self.onNext = onNext
        _model = State(initialValue: VerificationCodeViewModel(request: request, session: session))
    }

    var body: some View {
        AuthScaffold(content: {
            AuthTitle(title: "Enter the code", subtitle: model.subtitle)

            if model.status == .expired {
                ExpiredBanner()
            }

            VStack(alignment: .leading, spacing: Space.s20) {
                codeBoxes

                if let message = model.errorMessage {
                    HStack(alignment: .top, spacing: 6) {
                        BenahIconView(.alert, size: 14)
                        Text(message).benahFont(.caption)
                    }
                    .foregroundStyle(Color.benah.danger)
                    .accessibilityElement(children: .combine)
                }

                HStack {
                    if model.canResend && model.status != .expired {
                        AuthLink(title: "Resend code", action: resend)
                    } else {
                        Text(model.countdownText)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    AuthLink(title: "Didn't get a code?") { showHelp = true }
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.status)

            if let testCode = model.testSMSCode, !model.isLocked {
                TestSMSBanner(code: testCode) { model.code = testCode }
            }
        }, actions: {
            Button(action: primaryAction) {
                if model.isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text(model.primaryButtonTitle) }
            }
            .buttonStyle(.benah(.primary))
            .disabled(model.isWorking)
        })
        .task { await model.runClock() }
        .onAppear { isFieldFocused = true }
        .onChange(of: model.code) {
            if model.isReadyToAutoVerify { primaryAction() }
        }
        .sheet(isPresented: $showHelp) {
            DidntGetCodeSheet(phone: model.phoneText,
                              resendText: model.canResend ? "Send a new code now"
                                                          : "Available in \(model.countdownText.replacingOccurrences(of: "Resend code in ", with: ""))",
                              canResend: model.canResend,
                              onResend: { showHelp = false; resend() },
                              onChangeNumber: { showHelp = false; dismiss() })
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Code boxes

    private var codeBoxes: some View {
        ZStack {
            // The real (invisible) field.
            TextField("", text: $model.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFieldFocused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(width: 1, height: 1)
                .opacity(0.02)
                .disabled(model.isLocked)
                .accessibilityLabel("Verification code")
                .accessibilityValue(model.code.isEmpty ? "Empty" : model.code.map(String.init).joined(separator: " "))

            HStack(spacing: Space.s12) {
                ForEach(0..<VerificationCodeViewModel.length, id: \.self) { index in
                    DigitBox(digit: digit(at: index),
                             isActive: isFieldFocused && !model.isLocked
                                && index == min(model.code.count, VerificationCodeViewModel.length - 1),
                             hasError: model.showsErrorBoxes)
                }
            }
            .opacity(model.status == .tooManyAttempts ? 0.5 : 1)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { if !model.isLocked { isFieldFocused = true } }
            .accessibilityHidden(true)
        }
    }

    private func digit(at index: Int) -> String {
        guard index < model.code.count else { return "" }
        return String(model.code[model.code.index(model.code.startIndex, offsetBy: index)])
    }

    // MARK: - Actions

    private func primaryAction() {
        Task {
            let result = await model.primaryButtonTapped()
            if let toast = result.toast { showToast(toast) }
            if let next = result.route { onNext(next) } else { isFieldFocused = !model.isLocked }
        }
    }

    private func resend() {
        Task {
            if let toast = await model.resend() { showToast(toast) }
            isFieldFocused = true
        }
    }

    private func showToast(_ text: String) {
        toasts.show(text, tone: .success, reduceMotion: reduceMotion)
    }
}

// MARK: - Pieces

/// One digit on a line (premium style, no box). Navy line where the next digit goes;
/// red digit and line when the code was wrong or expired.
private struct DigitBox: View {
    let digit: String
    let isActive: Bool
    let hasError: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text(digit.isEmpty ? " " : digit)
                .benahFont(.amountL)
                .foregroundStyle(hasError ? Color.benah.danger : Color.benah.textPrimary)
                .frame(height: 40)
            Capsule()
                .fill(lineColor)
                .frame(height: isActive || hasError || !digit.isEmpty ? 3 : 2)
        }
        .frame(width: 40)
        .animation(.easeOut(duration: 0.15), value: isActive)
    }

    private var lineColor: Color {
        if hasError { return Color.benah.danger }
        if isActive { return Color.benah.brandNavy }
        return digit.isEmpty ? Color.benah.borderStrong : Color.benah.textPrimary
    }
}

/// Sample data only: looks like an SMS notification, so the app can be tested without a
/// phone. Tap to fill the code (like iOS's "From Messages" suggestion).
private struct TestSMSBanner: View {
    let code: String
    let onFill: () -> Void

    var body: some View {
        Button(action: onFill) {
            HStack(alignment: .top, spacing: Space.s12) {
                BenahIconView(.message, size: 18)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.benah.success, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Messages · test SMS").benahFont(.captionStrong)
                        Spacer()
                        Text("now").benahFont(.caption)
                    }
                    .foregroundStyle(Color.benah.textSecondary)
                    Text("Benah: Your code is \(code). Don't share it with anyone.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("Tap to fill").benahFont(.caption).foregroundStyle(Color.benah.brandNavy)
                }
            }
            .padding(Space.s12)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .elevation(.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Test SMS: your code is \(code.map(String.init).joined(separator: " ")). Double-tap to fill.")
    }
}

/// Figma OTP-ExpiredCode banner: amber tint, clock icon, title and explanation.
private struct ExpiredBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            BenahIconView(.clock, size: 18)
                .foregroundStyle(Color.benah.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("This code has expired")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.warning)
                Text("Codes are valid for 3 minutes. Request a new one to continue.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textPrimary)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s16)
        .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Figma OTP-DidntGetACode bottom sheet (without "Send via WhatsApp", see the view model).
private struct DidntGetCodeSheet: View {
    let phone: String
    let resendText: String
    let canResend: Bool
    let onResend: () -> Void
    let onChangeNumber: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                Text("Didn't get a code?")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    BenahIconView(.close, size: 16)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            Text("Codes can take up to a minute to arrive. Check the number is correct: \(phone).")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                HelpRow(icon: .refresh, tint: Color.benah.brandNavy, title: "Resend by SMS",
                        subtitle: resendText, action: onResend)
                    .disabled(!canResend)
                Divider()
                HelpRow(icon: .edit, tint: Color.benah.brandNavy, title: "Change mobile number",
                        subtitle: "Go back and edit your details", action: onChangeNumber)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s20)
        .benahScreenBackground()
    }
}

private struct HelpRow: View {
    let icon: BenahIcon
    let tint: Color
    let title: String
    let subtitle: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                BenahIconView(icon, size: 18)
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(subtitle).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
            .padding(.vertical, Space.s16)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        VerificationCodeView(
            request: VerificationRequest(phone: "39123456", verificationId: "preview", purpose: .logIn),
            session: AppSession.preview,
            onNext: { _ in })
    }
    .environment(ToastCenter())
}
