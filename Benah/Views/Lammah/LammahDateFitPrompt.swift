// LammahDateFitPrompt.swift
// Tells a member that the set date doesn't suit them. It only informs: leaving is up to them,
// from the Participants page. It sits over the whole app and listens live, so it appears the
// moment the date is decided, whichever screen the member is on. Only "OK" closes it.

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
            LammahPopupHeader(title: "This date doesn't suit you", message: message(for: lammah))
            Button {
                Task { await acknowledge(lammah) }
            } label: {
                if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("OK") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(busy)
        }
    }

    private func message(for lammah: Lammah) -> String {
        "\(lammah.title) is on \(lammah.confirmedDate?.lammahShortDay ?? "a set date"), a day you didn't say you're free."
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

    private func acknowledge(_ lammah: Lammah) async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).stayDespiteDate(lammah.id)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
