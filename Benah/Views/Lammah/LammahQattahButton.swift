// LammahQattahButton.swift
// Task: L8 · Costs
//
// Host only: collects a Lammah's costs in a custom-split Qattah with the members who are
// coming, each owing their share (LammahService.createCostQattah). Shown once the plan
// costs money. It can be tapped after "Confirm everything", because the shares depend on
// who is coming and a Qattah's shares can't be changed later.

import SwiftUI

struct LammahQattahButton: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isWorking = false
    @State private var confirmCreate = false
    @State private var openQattahId: String?

    private var peopleText: String {
        let count = lammah.costShares().count
        return "\(count) \(count == 1 ? "person" : "people")"
    }

    var body: some View {
        VStack(spacing: Space.s8) {
            if let qattahId = lammah.linkedQattahId {
                Button("Open the Qattah") { openQattahId = qattahId }
                    .buttonStyle(.benah(.primary))
            } else {
                Button {
                    confirmCreate = true
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Create a Qattah") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(!lammah.isFinalised || lammah.costShares().isEmpty || isWorking)
                if !lammah.isFinalised {
                    hint("Available after you confirm everything, so the shares don't change.")
                } else if lammah.costShares().isEmpty {
                    hint("Nobody is coming, so there is nothing to split.")
                }
            }
        }
        .alert("Create a Qattah?", isPresented: $confirmCreate) {
            Button("Create") { Task { await create() } }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("A custom split with the \(peopleText) coming. Each one is asked to pay their share.")
        }
        .navigationDestination(item: $openQattahId) { id in
            QattahDetailView(qattahId: id, title: "\(lammah.title) costs")
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
            .multilineTextAlignment(.center)
    }

    private func create() async {
        guard let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let id = try await LammahService(store: session.store, me: me).createCostQattah(lammah.id)
            toasts.show("Qattah created. Everyone coming can pay their share.", tone: .success,
                        reduceMotion: reduceMotion)
            openQattahId = id
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
