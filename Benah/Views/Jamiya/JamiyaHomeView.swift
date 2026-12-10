// JamiyaHomeView.swift
// Figma: JamiyaList_FatimaAlrafaei_202406461, JamiyaList-NewAccountEmpty_FatimaAlrafaei_202406461
// Task: J1 · Jam'iya list
//
// The Jam'iya tab: title with a + to create, then my Jam'iyas grouped by status.
// "Join with code" lives on Home (one place for every module), not here.

import SwiftUI

struct JamiyaHomeView: View {
    @Environment(AppSession.self) private var session

    @State private var jamiyas: [Jamiya] = []
    @State private var hasLoaded = false
    /// Set when the list can't be loaded (no connection, refused by the rules…), so a
    /// failure never looks like "you have no Jam'iyas yet".
    @State private var loadError: String?
    @State private var reloadToken = 0
    @State private var showCreate = false
    @State private var openJamiyaId: String?

    private var myId: String? { session.currentUser?.id }
    private var names: MemberNames { MemberNames.shared }

    // Same grouping as Home (Jamiya.listGroup), so both screens always agree.
    private var invitations: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .invitation } }
    private var waiting: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .waiting } }
    private var active: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .active } }
    private var completed: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .completed } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Monthly rotating savings")
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.jamiya)
                    HStack(alignment: .center) {
                        Text("Jam'iya")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { showCreate = true } label: {
                            BenahIconView(.plus, size: 18)
                                .foregroundStyle(Color.benah.brandNavy)
                                .frame(width: 36, height: 36)
                                .background(Color.benah.brandNavyTint, in: Circle())
                                .frame(width: 44, height: 44) // bigger tap area
                                .contentShape(Rectangle())
                        }
                        .disabled(session.currentUser?.isLimited == true)
                        .accessibilityLabel("Create a Jam'iya")
                    }
                }
                .padding(.top, Space.s16)

                if let loadError {
                    ErrorStateView(message: loadError) {
                        self.loadError = nil
                        hasLoaded = false
                        reloadToken += 1
                    }
                    .padding(.top, Space.s32)
                } else if hasLoaded && jamiyas.isEmpty {
                    emptyState
                } else if !hasLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, Space.s32)
                }

                section("Invitations", invitations)
                section("Waiting to start", waiting)
                section("In progress", active)
                section("Completed", completed)
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 110) // room for the floating tab bar
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openJamiyaId) { id in
            JamiyaDetailView(jamiyaId: id)
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow { newId in openJamiyaId = newId }
        }

        .task(id: "\(myId ?? "")-\(reloadToken)") { await listen() }
        // Opened from a notification (device banner or the in-app list).
        .onChange(of: NotificationRouter.shared.pendingJamiyaId, initial: true) { _, id in
            guard let id else { return }
            openJamiyaId = id
            NotificationRouter.shared.pendingJamiyaId = nil
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private func section(_ title: String, _ items: [Jamiya]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text(title)
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { jamiya in
                    Button { openJamiyaId = jamiya.id } label: { card(jamiya) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, Space.s8)
        }
    }

    private func card(_ jamiya: Jamiya) -> some View {
        let isHost = jamiya.isHost(myId)
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                JamiyaIconTile()
                VStack(alignment: .leading, spacing: 2) {
                    Text(jamiya.name)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(isHost
                         ? "\(jamiya.monthlyContribution.formatted()) a month · \(jamiya.memberCount) turns"
                         : "\(jamiya.monthlyContribution.formatted()) a month · hosted by \(names.name(jamiya.hostId))")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                StatusBadge(isHost ? "Host" : "Participant", tone: isHost ? .brand : .neutral)
            }

            HStack {
                StatusBadge(statusText(jamiya), tone: statusTone(jamiya))
                Spacer(minLength: Space.s8)
                Text(detailText(jamiya))
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.trailing)
            }

            if jamiya.status == .waiting {
                ProgressView(value: Double(jamiya.joinedIds.count), total: Double(max(jamiya.memberCount, 1)))
                    .tint(Color.benah.jamiyaSolid)
                    .accessibilityHidden(true)
            }
        }
        .benahCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(jamiya.name)")
    }

    private func statusText(_ jamiya: Jamiya) -> String {
        if let myId, jamiya.invited.contains(myId) { return "Invitation" }
        switch jamiya.status {
        case .waiting: return "Waiting to start"
        case .active:
            return jamiya.hasNotStartedYet ? jamiya.startsInText : "Round \(jamiya.currentRound) of \(jamiya.memberCount)"
        case .completed: return "Completed"
        }
    }

    private func statusTone(_ jamiya: Jamiya) -> BadgeTone {
        if let myId, jamiya.invited.contains(myId) { return .info }
        switch jamiya.status {
        case .waiting, .active: return .jamiya
        case .completed: return .success
        }
    }

    private func detailText(_ jamiya: Jamiya) -> String {
        if let myId, jamiya.invited.contains(myId) { return "Tap to accept or decline" }
        switch jamiya.status {
        case .waiting:
            return "\(jamiya.joinedIds.count) of \(jamiya.memberCount) joined"
        case .active:
            if let myId, jamiya.isLate(myId) { return "Your payment is late" }
            if let myId, let turn = jamiya.turns[myId] { return "Your turn: #\(turn) · \(jamiya.shortMonth(ofRound: turn))" }
            return "\(jamiya.paidCount) of \(jamiya.memberCount) paid"
        case .completed:
            return "All \(jamiya.memberCount) payouts made"
        }
    }

    private var emptyState: some View {
        VStack(spacing: Space.s12) {
            JamiyaIconTile(size: 72)
            Text("No Jam'iya yet")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Start a savings circle with people you trust. Got a code from a host? Use Join with a code on Home.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            Button("Create a Jam'iya") { showCreate = true }
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.brandNavy)
                .disabled(session.currentUser?.isLimited == true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s32)
        .padding(.horizontal, Space.s16)
    }

    // MARK: - Data

    private func listen() async {
        guard let myId else { return }
        do {
            for try await items in session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                       whereArray: "memberIds", contains: myId) {
                jamiyas = items.sorted { $0.createdAt > $1.createdAt }
                loadError = nil
                hasLoaded = true
                await names.load(items.map(\.hostId), from: session.store)
                if let me = session.currentUser {
                    let service = JamiyaService(store: session.store, me: me)
                    for jamiya in items where jamiya.isDueToStart { await service.autoStartIfDue(jamiya.id) }
                }
            }
        } catch {
            if !Task.isCancelled {
                loadError = "Your Jam'iyas couldn't be loaded. Check your connection and try again."
                print("⚠️ Jam'iya list: \(error)")
            }
            hasLoaded = true
        }
    }
}
