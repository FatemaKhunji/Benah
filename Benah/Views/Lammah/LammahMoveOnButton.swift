// LammahMoveOnButton.swift
// Task: L5 · Decisions about the date
//
// Host only: "Move on", at the top of the cards that show who has answered. The host goes on
// with the answers that are in, without waiting for the rest. It always asks first.

import SwiftUI

struct LammahMoveOnButton: View {
    /// Who hasn't answered yet, the host left out. People still invited count too.
    let waiting: [String]
    /// What they haven't done yet, e.g. "shared their days" or "voted".
    let action: String
    /// What happens to them, shown in the confirmation.
    let outcome: String
    /// Set when the host has to do their own part first, e.g. "Add your vote first".
    var blockedBy: String? = nil
    var isBusy = false
    let onMoveOn: @MainActor () async -> Void

    @State private var isAsking = false

    private var who: String {
        guard waiting.count <= 3 else { return "\(waiting.count) people haven't" }
        return MemberNames.shared.list(waiting, firstNamesOnly: true) + (waiting.count == 1 ? " hasn't" : " haven't")
    }

    var body: some View {
        Button { isAsking = true } label: {
            HStack(spacing: Space.s4) {
                Text("Move on").benahFont(.labelM)
                BenahIconView(.chevron, size: 12)
            }
            .fixedSize()
            .foregroundStyle(Color.benah.brandNavy)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel("Move on without waiting")
        .alert(blockedBy ?? "Move on without waiting?", isPresented: $isAsking) {
            if blockedBy == nil {
                Button("Move on") { Task { await onMoveOn() } }
                Button("Keep waiting", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text(blockedBy == nil ? "\(who) \(action) yet. \(outcome)" : "Then you can move on without the others.")
        }
    }
}
