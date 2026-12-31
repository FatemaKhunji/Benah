// JamiyaDetailView.swift
// Opens one Jam'iya and shows the right screen for its stage:
//   waiting   → WaitingRoomView   (J3 host waiting room, J6 member view)
//   active    → ActiveJamiyaView  (J7)
//   completed → CompletedJamiyaView (J6)
// It listens live, so when the host starts the Jam'iya everyone's screen switches by itself.

import SwiftUI

struct JamiyaDetailView: View {
    let jamiyaId: String
    /// Each new version, so the list underneath already shows it on the way back.
    let onUpdate: (Jamiya) -> Void

    @Environment(AppSession.self) private var session
    @State private var jamiya: Jamiya?
    @State private var isGone = false
    /// The live connection failed: what's shown may be out of date until it reconnects.
    @State private var isStale = false

    /// `known`: the copy the list already has, shown at once instead of the loading shapes.
    init(jamiyaId: String, known: Jamiya? = nil, onUpdate: @escaping (Jamiya) -> Void = { _ in }) {
        self.jamiyaId = jamiyaId
        self.onUpdate = onUpdate
        _jamiya = State(initialValue: known)
    }

    var body: some View {
        Group {
            if let jamiya {
                switch jamiya.status {
                case .waiting: WaitingRoomView(jamiya: jamiya)
                case .active: ActiveJamiyaView(jamiya: jamiya.withMarkedCash)
                case .completed: CompletedJamiyaView(jamiya: jamiya.withMarkedCash)
                }
            } else if isGone {
                gone
            } else {
                DetailSkeleton()
            }
        }
        // An administrator is looking at this group (task X2).
        .safeAreaInset(edge: .top, spacing: 0) { GroupReviewBanner(groupId: jamiyaId, takesNewPeople: jamiya.map { $0.status == .waiting } ?? true) }
        // Says so when what's shown may be out of date (no connection, or the live link broke).
        .safeAreaInset(edge: .top, spacing: 0) {
            if jamiya != nil && (isStale || !Connectivity.shared.isOnline) {
                HStack(spacing: Space.s8) {
                    ProgressView().controlSize(.mini)
                    Text("Not up to date · reconnecting…").benahFont(.caption)
                }
                .foregroundStyle(Color.benah.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s4)
                .background(Color.benah.bgCanvas)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        // Solid bar so cards don't scroll under the back and ⋯ buttons.
        .toolbarBackground(Color.benah.bgCanvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { await listen() }
    }

    private var gone: some View {
        VStack(spacing: Space.s16) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Color.benah.jamiya)
                .frame(width: 88, height: 88)
                .background(Color.benah.jamiyaTint, in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: Space.s8) {
                Text("This Jam'iya isn't available").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("You left it, the host removed you, or it was cancelled.")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)
        }
        .padding(Space.s24)
    }

    private func listen() async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        // If the live link breaks, keep showing the last data (marked out of date) and
        // try again every few seconds until this screen closes.
        while !Task.isCancelled {
            do {
                for try await latest in service.watch(jamiyaId) {
                    jamiya = latest
                    isStale = false
                    isGone = latest == nil
                    if let latest {
                        onUpdate(latest)
                        await MemberNames.shared.load(latest.memberIds, from: session.store)
                        if latest.isDueToStart { await service.autoStartIfDue(latest.id) }
                        await service.moveOnIfDue(latest)
                    }
                }
                return
            } catch {
                if Task.isCancelled { return }
                if jamiya == nil { isGone = true; return }
                isStale = true
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// Grey placeholder shapes while a Jam'iya loads (instead of a spinner).
private struct DetailSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            SkeletonBlock(width: 180, height: 26)
            SkeletonBlock(height: 120, cornerRadius: Radius.lg)
            SkeletonBlock(width: 120, height: 18)
            SkeletonBlock(height: 200, cornerRadius: Radius.lg)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s16)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
