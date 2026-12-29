// LammahDateFitPrompt.swift
// For a member the set date doesn't suit. People first: it only tells them. Place first:
// "Stay in or leave?". It sits over the whole app and listens live, so it appears the moment
// the date is decided, whichever screen the member is on. Only its buttons close it.

import SwiftUI

extension View {
    /// Put once, around the signed-in app.
    func lammahDateFitPrompt() -> some View { modifier(LammahDateFitPrompt()) }
}

private struct LammahDateFitPrompt: ViewModifier {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lammahs: [Lammah] = []
    @State private var busy = false

    /// One at a time: the next one shows once this one is answered.
    private var waiting: Lammah? {
        guard let myId = session.userId else { return nil }
        return lammahs.filter { $0.needsDateFitAnswer(myId) }.min { $0.id < $1.id }
    }

    func body(content: Content) -> some View {
        content
            .lammahPopup(isPresented: .constant(waiting != nil), mustAnswer: true) { popup }
            .task(id: session.userId) { await listen() }
    }

    @ViewBuilder
    private var popup: some View {
        if let lammah = waiting {
            LammahPopupHeader(
                title: lammah.confirmedDate == nil ? "These dates don't suit you" : "This date doesn't suit you",
                message: message(for: lammah))
            Button {
                Task { await stay(lammah) }
            } label: {
                if busy { ProgressView().tint(Color.benah.textOnBrand) }
                else { Text(lammah.approach == .dateFirst ? "OK" : "Continue anyway") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(busy)
            if lammah.approach == .placeFirst {
                Button("Leave the Lammah") { Task { await leave(lammah) } }
                    .buttonStyle(.benah(.destructive))
                    .disabled(busy)
            }
        }
    }

    private func message(for lammah: Lammah) -> String {
        if let day = lammah.confirmedDate {
            if lammah.approach == .dateFirst {
                return "\(lammah.title) is on \(day.lammahShortDay), a day you didn't say you're free."
            }
            return "\(lammah.title) is going ahead on \(day.lammahShortDay), a day you didn't say you're free. Do you want to stay in or leave?"
        }
        let days = lammah.candidateDates.sorted().map(\.lammahShortDay).joined(separator: ", ")
        return "The host is moving on with \(lammah.title). The vote is on \(days). Do you want to stay in or leave?"
    }

    private func listen() async {
        lammahs = []
        guard let myId = session.userId else { return }
        do {
            for try await items in session.store.listen(Lammah.self, in: FirestorePath.lammahs,
                                                        whereArray: "participantIds", contains: myId) {
                lammahs = items
            }
        } catch {}
    }

    private func stay(_ lammah: Lammah) async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).stayDespiteDate(lammah.id)
            if lammah.approach == .placeFirst {
                toasts.show("You're still in.", tone: .success, reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func leave(_ lammah: Lammah) async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).declineInvitation(lammah.id)
            toasts.show("You left \(lammah.title).", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
