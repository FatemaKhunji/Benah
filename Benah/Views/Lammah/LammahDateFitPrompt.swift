// LammahDateFitPrompt.swift
// Tells a member that the set date or time doesn't suit them. It only informs: leaving is up to them,
// from the Participants page. It belongs to the Lammah's own screen: it shows when the member opens
// that Lammah, or the moment the date is decided while they're in it. Only "OK" answers it.

import SwiftUI

extension View {
    /// Put on the screen of one Lammah, with its live copy.
    func lammahDateFitPrompt(_ lammah: Lammah?) -> some View { modifier(LammahDateFitPrompt(lammah: lammah)) }
}

private struct LammahDateFitPrompt: ViewModifier {
    let lammah: Lammah?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var busy = false

    /// This Lammah, while I still haven't seen that its date doesn't suit me.
    private var waiting: Lammah? {
        guard let myId = session.userId, let lammah, lammah.needsDateFitAnswer(myId) else { return nil }
        return lammah
    }

    func body(content: Content) -> some View {
        content
            .lammahPopup(isPresented: .constant(waiting != nil), mustAnswer: true) { popup }
    }

    @ViewBuilder
    private var popup: some View {
        if let lammah = waiting {
            LammahPopupHeader(title: isTimeOnly(lammah) ? "This time doesn't suit you" : "This date doesn't suit you",
                              message: message(for: lammah))
            Button {
                Task { await acknowledge(lammah) }
            } label: {
                if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("OK") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(busy)
        }
    }

    /// The day is fine for me and only the time isn't.
    private func isTimeOnly(_ lammah: Lammah) -> Bool {
        session.userId.map(lammah.timeDoesNotSuit) ?? false
    }

    private func message(for lammah: Lammah) -> String {
        let day = lammah.confirmedDate?.lammahShortDay ?? "a set date"
        if isTimeOnly(lammah), let parts = lammah.confirmedParts {
            return "\(lammah.title) is on \(day) at \(parts.summary), a time you didn't say you're free."
        }
        return "\(lammah.title) is on \(day), a day you didn't say you're free."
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
