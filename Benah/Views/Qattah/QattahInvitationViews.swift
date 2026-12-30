// QattahInvitationViews.swift
// An invitation to a collection, answered in two places like in Lammah and Jam'iya:
//   • QattahInvitationCard: in the envelope sheet
//   • QattahInvitationView: the whole page, when it's opened from a notification

import SwiftUI

/// Accept and Decline, with their toasts. Shared by the card and the page.
@Observable
@MainActor
private final class QattahInvitationAnswer {
    private(set) var isBusy = false

    /// Returns true when the answer was saved.
    func send(accept: Bool, _ qattah: Qattah, session: AppSession, toasts: ToastCenter, reduceMotion: Bool) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            let service = QattahInvitationService(session: session)
            if accept {
                try await service.accept(qattah.id)
                toasts.show("You've joined \(qattah.title).", tone: .success, reduceMotion: reduceMotion)
            } else {
                try await service.decline(qattah.id)
                toasts.show("Invitation declined", tone: .info, reduceMotion: reduceMotion)
            }
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }
}

private extension Qattah {
    /// "Collecting BHD 30.000", "Any amount".
    var goalText: String {
        target.map { "Collecting \($0.formatted())" } ?? "Any amount, no target"
    }
}

struct QattahInvitationCard: View {
    let qattah: Qattah
    let hostName: String
    let showsModule: Bool

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var answer = QattahInvitationAnswer()
    @State private var confirmDecline = false

    var body: some View {
        InvitationCardLayout(module: .qattah, title: qattah.title,
                             details: [qattah.goalText, "Hosted by \(hostName)"],
                             showsModule: showsModule,
                             busy: answer.isBusy,
                             onDecline: { confirmDecline = true },
                             onAccept: { send(accept: true) })
            .alert("Decline the invitation?", isPresented: $confirmDecline) {
                Button("Decline", role: .destructive) { send(accept: false) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(hostName) will be notified. To join later you'll need a new invitation.")
            }
    }

    private func send(accept: Bool) {
        Task {
            _ = await answer.send(accept: accept, qattah, session: session, toasts: toasts, reduceMotion: reduceMotion)
        }
    }
}

struct QattahInvitationView: View {
    let qattah: Qattah
    let hostName: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var answer = QattahInvitationAnswer()

    var body: some View {
        InvitationDetailLayout(module: .qattah, title: qattah.title, hostName: hostName, description: "",
                               rows: [
                                   .init(icon: .target, text: qattah.goalText),
                                   .init(icon: .users, text: "\(qattah.currentIds.count) people, including you"),
                                   .init(icon: .gift, text: "Giving is voluntary. You choose how much."),
                               ],
                               busy: answer.isBusy,
                               onDecline: { send(accept: false) },
                               onAccept: { send(accept: true) })
    }

    private func send(accept: Bool) {
        Task {
            let saved = await answer.send(accept: accept, qattah, session: session, toasts: toasts, reduceMotion: reduceMotion)
            // Accepted: the page turns into the collection by itself.
            if saved, !accept { dismiss() }
        }
    }
}
