// ResetPasswordFlow.swift
// Forgot PIN? → "Forgot your password too?": resets the password without signing out.
//   Reset your password (their own number) → Code → Choose a new password → back to the PIN
//
// 📘 Learning note: reusing the log in screens
// These are the same three screens as "Forgot your password?" on Log in. The difference is
// that someone is already signed in here, so the number is fixed to their account. Checking
// a code for another number would sign that other account in instead.

import SwiftUI

struct ResetPasswordFlow: View {
    /// The signed-in account's mobile number, 8 digits.
    let phone: String
    /// The new password is saved.
    let onReset: () -> Void

    @Environment(AppSession.self) private var session
    @State private var path: [AuthRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            PhoneEntryView(purpose: .resetPassword, prefill: phone, auth: session.auth,
                           fixedNumber: true, onNext: go)
                .navigationDestination(for: AuthRoute.self, destination: screen(for:))
        }
        .tint(Color.benah.brandNavy)
        .toastHost() // "New code sent" has to show above this page
    }

    @ViewBuilder
    private func screen(for route: AuthRoute) -> some View {
        switch route {
        case .code(let request):
            VerificationCodeView(request: request, session: session, canChangeNumber: false, onNext: go)
        case .newPassword(let userId):
            NewPasswordView(userId: userId, session: session, onSaved: onReset)
        case .phone, .logIn, .name:
            EmptyView() // never opened from here, see go(_:)
        }
    }

    private func go(_ route: AuthRoute) {
        switch route {
        case .code:
            path.append(route)
        case .newPassword(let userId), .name(let userId, _):
            // `.name` only means the profile couldn't be read just now; the code was right.
            guard userId == session.currentUser?.id else {
                Task { await session.signOut() } // never carry on in another account
                return
            }
            // Replaces the used code, so Back goes to "Reset your password".
            path = [.newPassword(userId: userId)]
        case .phone, .logIn:
            break
        }
    }
}
