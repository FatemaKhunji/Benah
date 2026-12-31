// CompletedJamiyasView.swift
// Task: J1 · Jam'iya list
//
// The finished and settled Jam'iyas in the same stack of cards as the tab. Opened from its Completed row.

import SwiftUI

struct CompletedJamiyasView: View {
    let jamiyas: [Jamiya]
    let myId: String

    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openJamiyaId: String?
    @State private var pull = JamiyaStackPull()
    @State private var position = ScrollPosition()
    @State private var hasAppeared = false
    /// Where the bar at the top ends.
    @State private var barBottom: CGFloat = 0

    /// The last one to end is in front.
    private var items: [Jamiya] {
        jamiyas.sorted { $0.date(ofRound: $0.memberCount) > $1.date(ofRound: $1.memberCount) }
    }

    var body: some View {
        let items = items
        ScrollView {
            if items.isEmpty {
                EmptyStateView(icon: .check, module: .jamiya, title: "Nothing completed yet",
                               message: "Jam'iyas you finish will appear here.")
            } else {
                JamiyaCardStack(jamiyas: items, myId: myId, pull: pull, onFrame: { wallet?.note($0.id, $1) }, open: { open($0, from: items) },
                                mayTighten: true)
                    .padding(Space.s20)
            }
        }
        // Too many for the screen: the front card is what shows first.
        .scrollPosition($position)
        .onAppear {
            // Only the first time: coming back from a Jam'iya, the page stays where it was.
            if !hasAppeared { position.scrollTo(edge: .bottom) }
            hasAppeared = true
        }
        .onScrollGeometryChange(for: CGFloat.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) }
            action: { _, distance in pull.distance = distance }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { barBottom = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Completed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: Space.s8) {
                    Text("Completed").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text("\(items.count)").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        .navigationDestination(item: $openJamiyaId) { id in
            JamiyaDetailView(jamiyaId: id, known: jamiyas.first { $0.id == id })
                .walletBackButton(id) { openJamiyaId = nil }
        }
        .onChange(of: openJamiyaId) { _, id in wallet?.pageChanged(to: id) }
    }

    private func open(_ jamiya: Jamiya, from items: [Jamiya]) {
        guard let wallet else { return openJamiyaId = jamiya.id }
        wallet.open(jamiya, in: items, myId: myId, pull: pull, reduceMotion: reduceMotion, barBottom: barBottom) {
            openJamiyaId = jamiya.id
        }
    }
}
