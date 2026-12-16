// JamiyaDetailView.swift
// Opens one Jam'iya and shows the right screen for its stage:
//   waiting   → WaitingRoomView   (J3 host waiting room, J6 member view)
//   active    → ActiveJamiyaView  (J7)
//   completed → CompletedJamiyaView (J6)
// It listens live, so when the host starts the Jam'iya everyone's screen switches by itself.

import SwiftUI

struct JamiyaDetailView: View {
    let jamiyaId: String

    @Environment(AppSession.self) private var session
    @State private var jamiya: Jamiya?
    @State private var isGone = false

    var body: some View {
        Group {
            if let jamiya {
                switch jamiya.status {
                case .waiting: WaitingRoomView(jamiya: jamiya)
                case .active: ActiveJamiyaView(jamiya: jamiya)
                case .completed: CompletedJamiyaView(jamiya: jamiya)
                }
            } else if isGone {
                ContentUnavailableView("This Jam'iya isn't available",
                                       systemImage: "person.2.slash",
                                       description: Text("You left it, the host removed you, or it was cancelled."))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        // Solid bar so cards don't scroll under the back and ⋯ buttons.
        .toolbarBackground(Color.benah.bgCanvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .task { await listen() }
    }

    private func listen() async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        do {
            for try await latest in service.watch(jamiyaId) {
                jamiya = latest
                isGone = latest == nil
                if let latest {
                    await MemberNames.shared.load(latest.memberIds, from: session.store)
                    if latest.isDueToStart { await service.autoStartIfDue(latest.id) }
                }
            }
        } catch {
            isGone = jamiya == nil
        }
    }
}
