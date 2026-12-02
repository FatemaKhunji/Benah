// FaceIDViews.swift
// Task A4 (Session), owner: Sarah.
//   FaceIDSetupView: "Unlock Benah with Face ID?", asked once after logging in.
//   LockView:        shown when Benah opens and Face ID is on. Face ID → Home;
//                    "Use password" as the fallback; "Log out" to switch account.
// Settings for this (turn Face ID on/off) belong in Profile & settings (task A5):
// they are the @AppStorage keys "faceIDEnabled" and "faceIDAsked".

import SwiftUI

struct FaceIDSetupView: View {
    let onDone: (_ enabled: Bool) -> Void

    @State private var isWorking = false
    private let kind = BiometricService.available

    var body: some View {
        AuthScaffold(showsBack: false, content: {
            VStack(spacing: Space.s16) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 112, height: 112)
                    .background(Color.benah.brandNavyTint, in: Circle())
                    .accessibilityHidden(true)
                Text("Unlock Benah with \(kind.name)?")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Your money and groups stay private. Open the app with a glance instead of a code or password.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 460)
        }, actions: {
            Button {
                isWorking = true
                Task {
                    // Asking once now also shows iOS's own permission message.
                    let ok = await BiometricService.authenticate(reason: "Turn on \(kind.name) for Benah.")
                    isWorking = false
                    onDone(ok)
                }
            } label: {
                if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Turn on \(kind.name)") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isWorking)

            Button("Not now") { onDone(false) }
                .buttonStyle(.benah(.tertiary))
        })
    }
}

struct LockView: View {
    let onUnlock: () -> Void

    @Environment(AppSession.self) private var session
    @State private var showPassword = false
    @State private var password = ""
    @State private var passwordError: String?
    @State private var isChecking = false
    private let kind = BiometricService.available

    var body: some View {
        VStack(spacing: Space.s20) {
            Spacer()
            BenahLogo(size: 96)
                .accessibilityHidden(true)
            Text(greeting)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Benah is locked.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)

            Button(action: unlockWithFace) {
                VStack(spacing: Space.s8) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 44))
                    Text("Unlock with \(kind.name)").benahFont(.labelM)
                }
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 180, height: 120)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Space.s8)

            Spacer()

            Button("Use password") { showPassword = true }
                .buttonStyle(.benah(.secondary))
            Button("Log out") { session.signOut() }
                .buttonStyle(.benah(.tertiary))
        }
        .padding(Space.s24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .benahScreenBackground()
        .task { unlockWithFace() }
        .sheet(isPresented: $showPassword) { passwordSheet }
    }

    private var greeting: String {
        if let name = session.currentUser?.firstName, !name.isEmpty { return "Welcome back, \(name)" }
        return "Welcome back"
    }

    private var passwordSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.s20) {
                Text("Enter your password")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                PasswordField(label: "Password", text: $password, error: passwordError)
                    .submitLabel(.go)
                    .onSubmit(checkPassword)
                Button(action: checkPassword) {
                    if isChecking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Unlock") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isChecking)
                Text("Forgot it? Log out, then choose \"Forgot password?\" on the log-in screen.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                Spacer()
            }
            .padding(Space.s20)
            .benahScreenBackground()
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func unlockWithFace() {
        Task {
            if await BiometricService.authenticate(reason: "Unlock Benah.") { onUnlock() }
        }
    }

    private func checkPassword() {
        guard let phone = session.auth.currentPhoneNumber else {
            passwordError = "Log out and log in again."
            return
        }
        isChecking = true
        passwordError = nil
        Task {
            do {
                _ = try await session.auth.signIn(phone: phone, password: password)
                showPassword = false
                onUnlock()
            } catch {
                passwordError = error.localizedDescription
            }
            isChecking = false
        }
    }
}

#Preview("Setup") { FaceIDSetupView(onDone: { _ in }) }
#Preview("Lock") {
    LockView(onUnlock: {}).environment(AppSession.preview)
}
