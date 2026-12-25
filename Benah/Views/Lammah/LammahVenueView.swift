// LammahVenueView.swift
// Figma: Venue-HostAddsPlaces, Venue-SuggestAPlace, Venue-MembersVote,
//        LammahHome-ChoosingVenue, LammahHome-VenueVoteOpen (_GhufranShehab_202406259)
// Task: L7 · Places
//
// The "choose the place" step of a people-first Lammah (stage .venueVote). It works like the date
// vote (LammahDateVoteView):
//   Before the vote opens: only the host sees the places page (add / remove, then "Open the vote").
//   Vote open:             everyone picks one place, with the votes shown next to each. After
//                          submitting you go back to the list; open the Lammah again to change it.
//                          The host also sees who has voted and can remind the rest.
//   When everyone has voted the place with the most votes is confirmed by the app. Only on a tie
//   does the host choose between the tied places ("Confirm") or add a new place.

import SwiftUI

struct LammahVenueView: View {
    /// The copy the live listener last sent.
    private let incoming: Lammah
    /// A copy read right after I saved something, so the page changes at once even if the live
    /// update is late. Dropped as soon as the listener sends a newer copy.
    @State private var fetched: Lammah?

    private var lammah: Lammah { fetched ?? incoming }

    init(lammah: Lammah) { self.incoming = lammah }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showAdd = false
    @State private var showReminder = false
    /// The place picked in the vote list (starts as my own vote).
    @State private var selectedId: String?
    @State private var isWorking = false

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: String? { myId.flatMap { lammah.venueVotes[$0] } }
    private var tied: [Venue] { lammah.venueTie }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text(lammah.isVenueVoteOpen ? "Vote on a place" : "Choose the place")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                LammahAgreedDateBanner(lammah: lammah)
                if lammah.isVenueVoteOpen { voteSection } else { placesSection }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(lammah.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showAdd) {
            LammahAddPlaceSheet(isSuggestion: false) { venue in
                guard let me = session.currentUser else { return }
                try await LammahService(store: session.store, me: me).addVenue(lammah.id, venue)
                toasts.show("\(venue.name) added.", tone: .success, reduceMotion: reduceMotion)
                await refresh()
            }
        }
        .sheet(isPresented: $showReminder) {
            LammahReminderSheet(people: lammah.waitingForVenueVote.filter { $0 != myId }, action: "voted") {
                await sendReminder()
            }
        }
        .onChange(of: incoming) { fetched = nil }
        .task(id: lammah.venueVotes[myId ?? ""]) {
            if selectedId == nil || selectedId == myVote { selectedId = myVote }
        }
        .task(id: lammah.venues.map(\.id)) {
            await names.load(lammah.venues.map(\.suggestedBy) + lammah.participantIds, from: session.store)
        }
    }

    // MARK: - Before the vote opens

    @ViewBuilder
    private var placesSection: some View {
        if isHost {
            VStack(alignment: .leading, spacing: Space.s12) {
                ForEach(lammah.venues) { venue in placeCard(venue) }
                // Below the options, not above them.
                addPlaceButton
                if lammah.venues.count < 2 {
                    Text("Add at least two places so everyone can vote.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
        } else {
            // Members don't see the host adding places.
            VStack(spacing: Space.s12) {
                LammahIconTile(icon: .pin, size: 64)
                Text("Waiting for location voting to start")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("\(names.name(lammah.hostId)) is adding places. You'll be told when you can vote.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s32)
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
                    if !placeSubtitle(venue).isEmpty {
                        Text(placeSubtitle(venue)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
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

    /// The area, e.g. "Sakhir" (only the host adds places, so there is no "added by").
    private func placeSubtitle(_ venue: Venue) -> String { venue.area }

    // MARK: - Vote open

    private func votes(for venue: Venue) -> Int {
        lammah.venueVoteCounts.first { $0.venue.id == venue.id }?.voterIds.count ?? 0
    }

    private var voteSection: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(spacing: Space.s12) {
                ForEach(lammah.venues) { venue in voteRow(venue) }
            }
            // Host only, and only to break a tie: add another place to vote on.
            if isHost && !tied.isEmpty { addPlaceButton }
            // Who has voted is for the host. Everyone else just sees the votes next to each place.
            if isHost && tied.isEmpty { progressCard }
        }
    }

    /// Host: who has voted, and a reminder for the ones who haven't.
    private var progressCard: some View {
        let done = lammah.memberCount - lammah.waitingForVenueVote.count
        let waitingOthers = lammah.waitingForVenueVote.filter { $0 != myId }
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(done) of \(lammah.memberCount) voted")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            ProgressView(value: Double(done), total: Double(max(lammah.memberCount, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                    let voted = lammah.venueVotes[id] != nil
                    LammahPlanMemberRow(userId: id, myId: myId,
                                        badge: voted ? "Voted" : "Waiting",
                                        tone: voted ? .success : .warning)
                        .padding(.vertical, Space.s8)
                        .overlay(alignment: .bottom) { if index < lammah.memberIds.count - 1 { Divider() } }
                }
            }
            if !waitingOthers.isEmpty {
                Button("Send a reminder") { showReminder = true }
                    .buttonStyle(.benah(.secondary))
            }
        }
        .benahCard()
    }

    /// A place to pick, with its number of votes next to it. On a tie the host can only pick
    /// one of the tied places.
    private func voteRow(_ venue: Venue) -> some View {
        let hostChoosing = isHost && !tied.isEmpty
        let selectable = !hostChoosing || tied.contains { $0.id == venue.id }
        let isSelected = selectedId == venue.id && selectable
        return HStack(spacing: Space.s12) {
            Button { if selectable { selectedId = venue.id } } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        if !voteSubtitle(venue).isEmpty {
                            Text(voteSubtitle(venue)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    Spacer(minLength: Space.s8)
                    let count = votes(for: venue)
                    Text("\(count) \(count == 1 ? "vote" : "votes")")
                        .benahFont(.captionStrong).foregroundStyle(Color.benah.textSecondary)
                    if selectable { RadioView(isSelected: isSelected) }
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
        .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                              lineWidth: isSelected ? 1.5 : 1)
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
                if isHost && !tied.isEmpty {
                    // Tie: the host chooses one of the tied places.
                    Button {
                        Task { await confirm() }
                    } label: {
                        if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Confirm") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(!tied.contains { $0.id == selectedId } || isWorking)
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

    @discardableResult
    private func run(success: String? = nil, _ work: (LammahService) async throws -> Void) async -> Bool {
        guard let me = session.currentUser else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await work(LammahService(store: session.store, me: me))
            if let success { toasts.show(success, tone: .success, reduceMotion: reduceMotion) }
            await refresh()
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }

    /// Reads the saved Lammah again so the page shows what I just changed.
    private func refresh() async {
        guard let me = session.currentUser,
              let latest = await LammahService(store: session.store, me: me).fetch(incoming.id) else { return }
        fetched = latest
    }

    private func remove(_ venue: Venue) async {
        await run { try await $0.removeVenue(lammah.id, venueId: venue.id) }
    }

    private func openVote() async {
        await run { try await $0.openVenueVote(lammah.id) }
    }

    /// Saves my vote and goes back to the list; opening the Lammah again lets me change it.
    private func vote() async {
        guard let selectedId else { return }
        if await run(success: "Your vote is in.", { try await $0.voteVenue(lammah.id, venueId: selectedId) }) {
            dismiss()
        }
    }

    private func confirm() async {
        guard let selectedId else { return }
        await run { try await $0.confirmVenue(lammah.id, venueId: selectedId) }
    }

    private func sendReminder() async -> Bool {
        guard let me = session.currentUser else { return false }
        do {
            let count = try await LammahService(store: session.store, me: me).remindToVote(lammah.id)
            toasts.show("Reminder sent to \(count) \(count == 1 ? "person" : "people").",
                        tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }
}
