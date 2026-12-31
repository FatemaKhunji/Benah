// DeleteAccountView.swift
// Privacy & security → Delete account. It first checks that nothing is still running (a group
// you host, a running Jam'iya, an open Qattah with money in it) and says why if something is.
// Tapping a reason opens that group; Back comes back here and checks again.
// Otherwise the person types their password and the account is deleted.
//
// 📘 Learning note: @State and async work
// `.task` runs the check when the screen opens. `@State` values change the screen when they
// change, so "Checking…", the list of reasons and the password field are one screen
// that shows a different part each time.

import SwiftUI

struct DeleteAccountView: View {
    @Environment(AppSession.self) private var session

    private enum Check { case checking, failed(String), blocked([DeleteBlocker]), allowed }
    @State private var check: Check = .checking
    /// The group opened from the list of reasons.
    @State private var opened: DeleteBlocker?
    @State private var password = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var confirm = false
    @State private var wrongTries = 0
    @FocusState private var focused: Bool

    private static let pauseKey = "deleteAccountPausedUntil"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                Text("Deleting your account removes your login and your profile. You can't undo it.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                VStack(alignment: .leading, spacing: Space.s8) {
                    Label("You leave Jam'iyas that haven't started. The host is told.", systemImage: "rectangle.portrait.and.arrow.right")
                    Label("Your name stays in finished groups as \"Deleted member\".", systemImage: "person.crop.circle.badge.xmark")
                    Label("Payment records other people were paid stay with them.", systemImage: "doc.text")
                    Label("You can create a new account with the same number later.", systemImage: "arrow.clockwise")
                }
                .labelReservedIconWidth(Space.s16)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)

                switch check {
                case .checking:
                    VStack(alignment: .leading, spacing: Space.s8) {
                        SkeletonBlock(width: 220, height: 18)
                        SkeletonBlock(height: 14)
                        SkeletonBlock(width: 180, height: 14)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Checking")
                case .failed(let text):
                    message(text)
                    Button("Try again") { Task { await runCheck() } }
                        .buttonStyle(.benah(.secondary))
                case .blocked(let reasons):
                    VStack(alignment: .leading, spacing: Space.s8) {
                        Text("You can't delete your account yet")
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        ForEach(reasons) { reasonRow($0) }
                        Text(reasons.count == 1 ? "Once this is sorted, come back here." : "Once these are sorted, come back here.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                        // Shown but greyed out, so it's clear why it can't be pressed (29 Dec, Sarah).
                        Button("Delete my account") {}
                            .buttonStyle(.benah(.destructive))
                            .disabled(true)
                            .accessibilityHint("Not available yet. See the reasons above.")
                    }
                    .benahCard()
                case .allowed:
                    VStack(alignment: .leading, spacing: Space.s12) {
                        Text("Type your password to confirm")
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        SecureField("Password", text: $password)
                            .focused($focused)
                            .padding(.horizontal, Space.s16)
                            .frame(height: 44)
                            .background(Color.black.opacity(0.06), in: Capsule())
                        if let problem { message(problem) }
                        Button("Delete my account") { confirm = true }
                            .buttonStyle(.benah(.destructive))
                            .disabled(password.isEmpty || busy)
                    }
                    .benahCard()
                }
            }
            .padding(Space.s20)
            .padding(.bottom, 80)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .benahScreenBackground()
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Delete account")
        .task { await runCheck() } // also on the way back from a group
        .navigationDestination(item: $opened) { groupPage($0) }
        .alert("Delete your account?", isPresented: $confirm) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out and you won't be able to get this account back.")
        }
    }

    /// Red, and a button when there is a group to open.
    @ViewBuilder
    private func reasonRow(_ reason: DeleteBlocker) -> some View {
        if reason.groupId == nil {
            reasonLabel(reason)
        } else {
            Button { opened = reason } label: {
                HStack(spacing: Space.s8) {
                    reasonLabel(reason)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(Color.benah.danger)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it")
        }
    }

    private func reasonLabel(_ reason: DeleteBlocker) -> some View {
        Label(reason.text, systemImage: "exclamationmark.circle")
            .benahFont(.bodyM)
            .foregroundStyle(Color.benah.danger)
            .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private func groupPage(_ reason: DeleteBlocker) -> some View {
        if let id = reason.groupId {
            switch reason.module {
            case .jamiya: JamiyaDetailView(jamiyaId: id)
            case .lammah: LammahDetailView(lammahId: id)
            case .qattah: QattahDetailView(qattahId: id, title: "Qattah")
            case nil: EmptyView()
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.danger)
    }

    private func runCheck() async {
        // Back from a group: the list stays while it's checked again.
        if case .blocked = check {} else { check = .checking }
        do {
            let reasons = try await DeleteAccountService(session: session).blockers()
            check = reasons.isEmpty ? .allowed : .blocked(reasons)
        } catch {
            check = .failed("Couldn't check your groups. Check your connection and try again.")
        }
    }

    /// 5 wrong passwords pause this screen for a minute, like the other password pop-ups.
    private func pausedMessage() -> String? {
        guard let until = UserDefaults.standard.object(forKey: Self.pauseKey) as? Date, until > .now else { return nil }
        return "Too many tries. Try again in \(Int(until.timeIntervalSinceNow.rounded(.up))) seconds."
    }

    private func delete() async {
        if let paused = pausedMessage() { problem = paused; return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            try await DeleteAccountService(session: session).delete(password: password)
            // The service signs out: the app goes back to Log in by itself.
        } catch {
            switch error {
            case AuthError.wrongPassword, AuthError.wrongEmailPassword:
                wrongTries += 1
                if wrongTries >= 5 {
                    wrongTries = 0
                    UserDefaults.standard.set(Date.now.addingTimeInterval(60), forKey: Self.pauseKey)
                    problem = pausedMessage()
                } else {
                    let left = 5 - wrongTries
                    problem = "That password isn't right. \(left) \(left == 1 ? "try" : "tries") left."
                }
            case DeleteAccountError.blocked:
                await runCheck()
            default:
                problem = "Couldn't delete your account. Check your connection and try again."
            }
            password = ""
        }
    }
}
