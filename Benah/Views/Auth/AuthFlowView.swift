// AuthFlowView.swift
// Tasks A2/A3, owner: Sarah. What a logged-out user sees (RootView shows it).
// One NavigationStack holds the account screens; the map is in ViewModels/AuthFlow.swift.

import SwiftUI

struct AuthFlowView: View {
    @Environment(AppSession.self) private var session
    @State private var path: [AuthRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            OnboardingView(onCreateAccount: { path.append(.phone(.createAccount, prefill: nil)) },
                           onLogIn: { path.append(.logIn(prefill: nil)) })
                .navigationDestination(for: AuthRoute.self, destination: screen(for:))
        }
        .tint(Color.benah.brandNavy)
        .onAppear {
            // Just signed out: show Log in right away (back arrow still leads to the welcome screen).
            guard session.opensLogInAfterSignOut else { return }
            session.opensLogInAfterSignOut = false
            var noAnimation = Transaction()
            noAnimation.disablesAnimations = true
            withTransaction(noAnimation) { path = [.logIn(prefill: nil)] }
        }
    }

    @ViewBuilder
    private func screen(for route: AuthRoute) -> some View {
        switch route {
        case .phone(let purpose, let prefill):
            PhoneEntryView(purpose: purpose, prefill: prefill, auth: session.auth,
                           store: session.store, onNext: go)
        case .logIn(let prefill):
            LogInView(session: session, prefill: prefill, onNext: go)
        case .code(let request):
            VerificationCodeView(request: request, session: session, onNext: go)
        case .name(let userId, let phone):
            NameView(userId: userId, phone: phone, session: session)
        case .newPassword(let userId):
            NewPasswordView(userId: userId, session: session)
        }
    }

    private func go(_ route: AuthRoute) {
        path.append(route)
    }
}
