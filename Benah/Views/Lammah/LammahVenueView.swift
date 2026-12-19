// LammahVenueView.swift
// Figma: Venue-HostAddsPlaces, Venue-SuggestAPlace, Venue-MembersVote,
//        LammahHome-ChoosingVenue, LammahHome-VenueVoteOpen (_GhufranShehab_202406259)
// Task: L7 · Places
//
// The "choose the place" step of a people-first Lammah (stage .venueVote). It sits inside
// LammahDetailView's navigation stack and is given the latest copy of the Lammah each time.
//   Before the vote opens:  the host adds places (or confirms the only one). Members wait: only
//                           the host sees the add-a-place page.
//   Vote open:              everyone picks one place. Once everyone has voted the host can confirm
//                           one. If places are tied the host is told, and can pick one or add a place.

import SwiftUI

struct LammahVenueView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showAdd = false
    /// The place picked in the vote list (starts as my own vote).
    @State private var selectedId: String?
    @State private var isWorking = false
    /// The place the host is about to confirm, while the alert is showing.
    @State private var venueToConfirm: Venue?

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: String? { myId.flatMap { lammah.venueVotes[$0] } }
    private var selectedVenue: Venue? { lammah.venues.first { $0.id == selectedId } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                if lammah.isVenueVoteOpen { voteSection } else { placesSection }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showAdd) {
            LammahAddPlaceSheet(isSuggestion: false) { venue in
                guard let me = session.currentUser else { return }
                try await LammahService(store: session.store, me: me).addVenue(lammah.id, venue)
                toasts.show("\(venue.name) added.", tone: .success, reduceMotion: reduceMotion)
            }
        }
        .alert("Confirm \(venueToConfirm?.name ?? "this place")?",
               isPresented: Binding(get: { venueToConfirm != nil }, set: { if !$0 { venueToConfirm = nil } })) {
            Button("Confirm") {
                if let venue = venueToConfirm { Task { await confirm(venue) } }
            }
            Button("Not yet", role: .cancel) { venueToConfirm = nil }
        } message: {
            Text("Everyone invited will be told where it is. This can't be undone.")
        }
        .task(id: lammah.venueVotes[myId ?? ""]) {
            if selectedId == nil || selectedId == myVote { selectedId = myVote }
        }
        .task(id: lammah.venues.map(\.id)) {
            await names.load(lammah.venues.map(\.suggestedBy) + lammah.participantIds, from: session.store)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(lammah.isVenueVoteOpen ? "Vote on a place" : "Choose the place")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let when = lammah.confirmedWhenText {
                Label {
                    Text(when).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                } icon: {
                    BenahIconView(.calendar, size: 16).foregroundStyle(Color.benah.lammah)
                }
            }
            Text(headerText)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var headerText: String {
        if lammah.isVenueVoteOpen {
            return isHost ? "Vote for the place you'd like. You can confirm one once everyone has voted."
                          : "Pick the place you'd like. The host confirms the winner."
        }
        return isHost ? "Add the places you're considering, then open the vote."
                      : "The host is choosing the places. You'll vote on them next."
    }

    // MARK: - Before the vote opens

    private var placesSection: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            if !isHost {
                // Members don't see the host adding places: they wait for the vote.
                VStack(spacing: Space.s12) {
                    LammahIconTile(icon: .pin, size: 64)
                    Text("The host is choosing the place").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text("You'll get a notification when it's time to vote.")
                        .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s32)
            } else if lammah.venues.isEmpty {
                VStack(spacing: Space.s12) {
                    LammahIconTile(icon: .pin, size: 64)
                    Text("No places yet").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text("Add the first place to get started.")
                        .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s32)
            } else {
                ForEach(lammah.venues) { venue in placeCard(venue) }
            }

            if isHost {
                addPlaceButton
            }

            if lammah.venues.count == 1 && isHost {
                NoticeCard(icon: .info, title: "Only one place",
                           message: "Add another to start a vote, or confirm this place for everyone.", tone: .info)
            } else if lammah.venues.count < 2 && isHost {
                NoticeCard(icon: .info, title: "Add at least two places",
                           message: "Members vote once there are two or more to choose from.", tone: .info)
            }
        }
    }

    private var addPlaceButton: some View {
        Button { showAdd = true } label: {
            HStack(spacing: Space.s8) {
                BenahIconView(.plus, size: 16)
                Text("Add a place")
            }
        }
        .buttonStyle(.benah(.secondary))
        .disabled(isWorking || lammah.venues.count >= 8 || session.currentUser?.isLimited == true)
    }

    private func placeCard(_ venue: Venue) -> some View {
        let canRemove = isHost
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                LammahIconTile(icon: .pin)
                VStack(alignment: .leading, spacing: 2) {
                    Text(venue.name).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text(placeSubtitle(venue)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                StatusBadge(venue.lammahCostText, tone: venue.cost == nil ? .neutral : .lammah)
            }
            HStack {
                NavigationLink {
                    LammahPlaceDetailsView(lammah: lammah, venue: venue)
                } label: {
                    Text("Details").benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
                }
                Spacer()
                if isHost && lammah.venues.count == 1 {
                    Button("Confirm this place") { venueToConfirm = venue }
                        .buttonStyle(.benah(.primary, size: .small, fullWidth: false))
                        .disabled(isWorking)
                }
                if canRemove {
                    Button { Task { await remove(venue) } } label: {
                        BenahIconView(.trash, size: 16)
                            .foregroundStyle(Color.benah.danger)
                            .frame(width: 36, height: 36)
                            .background(Color.benah.dangerTint, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityLabel("Remove \(venue.name)")
                }
            }
        }
        .benahCard()
    }

    /// "Sakhir · Suggested by Huda Kamal"
    private func placeSubtitle(_ venue: Venue) -> String {
        var parts: [String] = []
        if !venue.area.isEmpty { parts.append(venue.area) }
        parts.append(venue.suggestedBy == lammah.hostId ? "Added by the host" : "Suggested by \(names.name(venue.suggestedBy))")
        return parts.joined(separator: " · ")
    }

    // MARK: - Vote open

    private var voteSection: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            tieBanner
            ForEach(Array(lammah.venueVoteCounts.enumerated()), id: \.offset) { _, entry in
                voteRow(entry.venue, votes: entry.voterIds.count)
            }

            let waiting = lammah.waitingForVenueVote
            VStack(alignment: .leading, spacing: 4) {
                Text("\(lammah.venueVotes.count) of \(lammah.memberCount) voted")
                    .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                if !waiting.isEmpty {
                    Text("Waiting for \(names.list(waiting, firstNamesOnly: true))")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.top, Space.s4)
            .accessibilityElement(children: .combine)
        }
    }

    /// Everyone voted and places are level: the host picks one or adds a new place.
    @ViewBuilder
    private var tieBanner: some View {
        let tied = lammah.venueTie
        if !tied.isEmpty {
            let tiedNames = tied.map(\.name).joined(separator: " and ")
            if isHost {
                VStack(alignment: .leading, spacing: Space.s12) {
                    LammahPlanBanner(title: "It's a tie",
                                     message: "\(tiedNames) have the same votes. Select the place you choose and confirm it, or add a new place.",
                                     tone: .warning)
                    addPlaceButton
                }
            } else {
                LammahPlanBanner(title: "It's a tie",
                                 message: "\(tiedNames) have the same votes. \(names.firstName(lammah.hostId)) will decide.",
                                 tone: .info)
            }
        }
    }

    private func voteRow(_ venue: Venue, votes: Int) -> some View {
        let isSelected = selectedId == venue.id
        return HStack(spacing: Space.s12) {
            Button { selectedId = venue.id } label: {
                HStack(spacing: Space.s12) {
                    RadioView(isSelected: isSelected)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text(voteSubtitle(venue)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: Space.s8)
                    Text("\(votes) \(votes == 1 ? "vote" : "votes")")
                        .benahFont(.captionStrong).foregroundStyle(Color.benah.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            NavigationLink {
                LammahPlaceDetailsView(lammah: lammah, venue: venue)
            } label: {
                BenahIconView(.chevron, size: 14)
                    .foregroundStyle(Color.benah.textTertiary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Details for \(venue.name)")
        }
        .padding(.leading, Space.s16)
        .padding(.vertical, Space.s8)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(isSelected ? Color.benah.brandNavy : Color.clear, lineWidth: 2)
        }
    }

    /// "BHD 180.000 · Sakhir"
    private func voteSubtitle(_ venue: Venue) -> String {
        [venue.lammahCostText, venue.area].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if lammah.isVenueVoteOpen {
            BottomActionBar {
                // The host can only confirm once everyone has voted.
                if isHost && lammah.everyoneVotedOnVenue {
                    Button {
                        if let venue = selectedVenue { venueToConfirm = venue }
                    } label: { Text(selectedVenue.map { "Confirm \($0.name)" } ?? "Pick a place to confirm") }
                        .buttonStyle(.benah(.primary))
                        .disabled(selectedVenue == nil || isWorking)
                    if selectedId != nil && selectedId != myVote {
                        Button("Change my vote") { Task { await vote() } }
                            .buttonStyle(.benah(.secondary))
                            .disabled(isWorking)
                    }
                } else {
                    Button {
                        Task { await vote() }
                    } label: {
                        if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
                        else { Text(myVote == nil ? "Submit my vote" : "Change my vote") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(selectedId == nil || selectedId == myVote || isWorking)
                }
            }
        } else if isHost && lammah.venues.count >= 2 {
            BottomActionBar {
                Button {
                    Task { await openVote() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Open the vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
            }
        }
    }

    // MARK: - Actions

    private func run(success: String? = nil, _ work: (LammahService) async throws -> Void) async {
        guard let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await work(LammahService(store: session.store, me: me))
            if let success { toasts.show(success, tone: .success, reduceMotion: reduceMotion) }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func remove(_ venue: Venue) async {
        await run { try await $0.removeVenue(lammah.id, venueId: venue.id) }
    }

    private func openVote() async {
        await run(success: "The vote is open. Everyone has been told.") { try await $0.openVenueVote(lammah.id) }
    }

    private func vote() async {
        guard let selectedId else { return }
        await run(success: "Your vote was saved.") { try await $0.voteVenue(lammah.id, venueId: selectedId) }
    }

    private func confirm(_ venue: Venue) async {
        venueToConfirm = nil
        await run(success: "\(venue.name) is confirmed. Everyone has been told.") {
            try await $0.confirmVenue(lammah.id, venueId: venue.id)
        }
    }
}
