// LammahVenueView.swift
// Figma: Venue-HostAddsPlaces, Venue-SuggestAPlace, Venue-MembersVote,
//        LammahHome-ChoosingVenue, LammahHome-VenueVoteOpen (_GhufranShehab_202406259)
// Task: L7 · Places
//
// The "choose the place" step of a people-first Lammah (stage .venueVote). It works like the date
// vote (LammahDateVoteView):
//   Before the vote opens: the host adds or removes locations, then taps "Open a vote" (with a
//                          single location it's "Submit": that one is chosen). Members wait.
//   Vote open:             members vote and can suggest more locations.
//   Vote open:             everyone picks one place, with the votes shown next to each. You stay
//                          on the page after submitting and can change your vote.
//                          The host also sees who has voted and can remind the rest.
//   When everyone has voted the place with the most votes is confirmed by the app. On a tie the
//   vote closes and a pop-up asks the host to go with one of the tied places or change the
//   places, which starts the vote again. Same as a tie on dates.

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showAdd = false
    @State private var showReminder = false
    /// The place picked in the vote list (starts as my own vote).
    @State private var selectedId: String?
    @State private var isWorking = false
    /// The tied place the host tapped in the pop-up.
    @State private var tiePick: String?
    @State private var showPopup = false
    /// The host said no to asking people to vote again, so the choice pop-up shows.
    @State private var declinedRevote = false
    @State private var showPickAgain = false
    @State private var showEditPlaces = false
    /// My choice would cause a tie (last voter).
    @State private var showWouldTie = false
    /// A member's suggestion the host is about to delete.
    @State private var suggestionToDelete: Venue?
    /// Submitting a single location chooses it, so it's confirmed first.
    @State private var showSingleSubmit = false

    /// Stands for "No preference" in the vote list.
    private static let noVote = "no-preference"

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: String? {
        guard let myId else { return nil }
        return lammah.venueSkipped.contains(myId) ? Self.noVote : lammah.venueVotes[myId]
    }
    /// The vote closed with nobody choosing a place.
    private var nobodyPicked: Bool { lammah.venueVotes.isEmpty }
    private var tied: [Venue] { lammah.venueTie }
    /// I said "Not sure yet": no voting, I wait for the result.
    private var iSkipped: Bool { myId.map { lammah.skipped.contains($0) } ?? false }
    /// Members who voted outside the tie and can still be asked.
    private var outsiders: [String] { lammah.venueTieOutsiders }
    private var iMustRevote: Bool { lammah.stage == .venueVote && (myId.map(lammah.needsRevote) ?? false) }
    /// Others are choosing again, so there's nothing for me to do.
    private var waitingForRevote: Bool { !lammah.pendingRevoteIds.isEmpty && !iMustRevote }
    /// The places I can pick from.
    private var options: [Venue] {
        iMustRevote ? lammah.venues.filter { (lammah.revoteVenueIds ?? []).contains($0.id) } : lammah.venues
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text(!tied.isEmpty ? (nobodyPicked ? "Nobody picked a place" : "It's a tie") : lammah.isVenueVoteOpen ? "Vote on a place" : "Choose the place")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                LammahJoinCode(lammah: lammah)
                LammahAgreedDateBanner(lammah: lammah)
                if !tied.isEmpty { closedVote }
                else if lammah.isVenueVoteOpen && waitingForRevote { revoteWaiting }
                else if lammah.isVenueVoteOpen { voteSection }
                else { placesSection }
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
            LammahAddPlaceSheet(isSuggestion: !isHost) { venue in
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
        .fullScreenCover(isPresented: $showEditPlaces, onDismiss: { Task { await refresh() } }) {
            LammahEditPlacesView(lammah: lammah)
        }
        .lammahPopup(isPresented: $showPopup) {
            if !outsiders.isEmpty && !declinedRevote { revotePopup } else { tiePopup }
        }
        .lammahPopup(isPresented: $showPickAgain) {
            LammahPopupHeader(title: "Please choose again",
                              message: "There's a tie. Pick one of the tied places.")
            Button("Choose") { showPickAgain = false }
                .buttonStyle(.benah(.primary))
        }
        .task(id: iMustRevote) { showPickAgain = iMustRevote }
        .lammahPopup(isPresented: $showWouldTie) {
            LammahPopupHeader(title: "Please choose another option",
                              message: "You're the last to vote, and this choice would cause a tie.")
            Button("OK") { showWouldTie = false }
                .buttonStyle(.benah(.primary))
        }
        .alert("Submit \(lammah.venues.first?.name ?? "this location")?", isPresented: $showSingleSubmit,
               presenting: lammah.venues.first) { venue in
            Button("Submit") { Task { await goWith(venue) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("With one location there's no vote. It will be the location.")
        }
        .alert("Delete \(suggestionToDelete?.name ?? "this location")?",
               isPresented: Binding(get: { suggestionToDelete != nil }, set: { if !$0 { suggestionToDelete = nil } }),
               presenting: suggestionToDelete) { venue in
            Button("Delete", role: .destructive) { Task { await delete(venue) } }
            Button("Cancel", role: .cancel) {}
        } message: { venue in
            Text("\(names.firstName(venue.suggestedBy)) suggested it. Anyone who voted for it will need to vote again.")
        }
        .task(id: tied.map(\.id)) {
            declinedRevote = false
            tiePick = nil
            showPopup = hasDecision
        }
        .onChange(of: incoming) { fetched = nil }
        .task(id: myVote) {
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
                    Text(lammah.venues.isEmpty
                         ? "Add one location to choose it, or two or more to open a vote."
                         : "Submit this location, or add another to open a vote.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
        } else {
            waitingRoom
        }
    }

    /// Members don't see the places until the vote opens.
    private var waitingRoom: some View {
        VStack(spacing: Space.s12) {
            LammahIconTile(icon: .pin, size: 64)
            Text("Waiting for the location")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Text(iSkipped ? "You're not voting. You'll be told when it's decided."
                          : "\(names.firstName(lammah.hostId)) is setting it up. You'll be told when it's decided, or if there's a vote.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s24)
    }

    private var addPlaceButton: some View {
        Button { showAdd = true } label: {
            HStack(spacing: Space.s8) {
                BenahIconView(.plus, size: 16)
                Text(isHost ? "Add a location" : "Suggest a location")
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

    /// The area, e.g. "Sakhir", and who suggested it when that wasn't the host.
    private func placeSubtitle(_ venue: Venue) -> String {
        let suggested = venue.suggestedBy == lammah.hostId ? ""
            : "Suggested by \(venue.suggestedBy == myId ? "you" : names.firstName(venue.suggestedBy))"
        return [venue.area, suggested].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Vote open

    private func votes(for venue: Venue) -> Int {
        lammah.venueVoteCounts.first { $0.venue.id == venue.id }?.voterIds.count ?? 0
    }

    private var voteSection: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            if iSkipped {
                LammahPlanBanner(title: "You're not voting",
                                 message: "You'll be told when the location is decided.")
            } else {
                // Not one of the locations, so it sits on top as its own card.
                skipVoteCard
                VStack(spacing: Space.s12) {
                    ForEach(options) { venue in voteRow(venue) }
                }
                // Not while people are choosing again between tied places.
                if !isHost && lammah.approach == .dateFirst && lammah.venues.count < 8
                    && lammah.pendingRevoteIds.isEmpty {
                    addPlaceButton
                }
            }
            // Who has voted is for the host. Everyone else just sees the votes next to each place.
            if isHost { progressCard }
        }
    }

    /// Host: who has voted, and a reminder for the ones who haven't.
    private var progressCard: some View {
        let voterCount = lammah.askedToVoteIds.count
        let done = voterCount - lammah.waitingForVenueVote.count
        let waitingOthers = lammah.waitingForVenueVote.filter { $0 != myId }
        let awaited = waitingOthers + lammah.awaitedInvitedIds
        // The host hasn't voted yet, so can't move on.
        let iStillVote = myId.map(lammah.waitingForVenueVote.contains) ?? false
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                Text("\(done) of \(voterCount) voted")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: 0)
                if !awaited.isEmpty {
                    LammahMoveOnButton(waiting: awaited, action: "voted",
                                       outcome: "The vote will close with the votes you have. If there's a tie, you choose.",
                                       blockedBy: iStillVote ? "Add your vote first" : nil,
                                       isBusy: isWorking) {
                        await run { try await $0.moveOnWithoutWaiting(lammah.id, from: .venueVote) }
                    }
                }
            }
            ProgressView(value: Double(done), total: Double(max(voterCount, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                    let voted = !lammah.waitingForVenueVote.contains(id)
                    let skipped = lammah.venueSkipped.contains(id) || lammah.skipped.contains(id)
                    LammahPlanMemberRow(userId: id, myId: myId,
                                        badge: skipped ? "Not voting" : (voted ? "Voted" : "Waiting"),
                                        tone: skipped ? .neutral : (voted ? .success : .warning))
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

    /// A place to pick, with its number of votes next to it.
    private func voteRow(_ venue: Venue) -> some View {
        let isSelected = selectedId == venue.id
        // A place a member suggested says who, and the host can delete it.
        let isSuggestion = venue.suggestedBy != lammah.hostId
        let canDelete = isHost && isSuggestion
        let row = HStack(spacing: Space.s12) {
            Button { selectedId = venue.id } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        if !voteSubtitle(venue).isEmpty {
                            Text(voteSubtitle(venue)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                        if isSuggestion {
                            Text("Suggested by \(venue.suggestedBy == myId ? "you" : names.name(venue.suggestedBy))")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.brandNavy)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: Space.s8)
                    let count = votes(for: venue)
                    Text("\(count) \(count == 1 ? "vote" : "votes")")
                        .benahFont(.captionStrong).foregroundStyle(Color.benah.textSecondary)
                    RadioView(isSelected: isSelected)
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
        return VStack(alignment: .trailing, spacing: 0) {
            // Top corner, on its own line so it can't be hit by mistake.
            if canDelete {
                Button { suggestionToDelete = venue } label: {
                    BenahIconView(.trash, size: 16)
                        .foregroundStyle(Color.benah.danger)
                        .frame(width: 44, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isWorking)
                .accessibilityLabel("Delete \(venue.name)")
            }
            row
        }
        .padding(.leading, Space.s16)
        .padding(.top, canDelete ? Space.s4 : Space.s8)
        .padding(.bottom, Space.s8)
        .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                              lineWidth: isSelected ? 1.5 : 1)
        }
    }

    private var skipVoteCard: some View {
        let isSelected = selectedId == Self.noVote
        return HStack(spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Not sure you can attend?")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("You can skip this place vote.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s8)
            Button { selectedId = Self.noVote } label: {
                HStack(spacing: 6) {
                    if isSelected { BenahIconView(.check, size: 14) }
                    Text("Skip vote").benahFont(.labelM).lineLimit(1)
                }
                .fixedSize()
                .foregroundStyle(isSelected ? Color.benah.textOnBrand : Color.benah.brandNavy)
                .padding(.horizontal, Space.s12)
                .frame(minHeight: 44)
                .background(isSelected ? Color.benah.brandNavySolid : Color.benah.bgSurface,
                            in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .strokeBorder(isSelected ? Color.clear : Color.benah.borderDefault, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("I won't vote on the location")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .padding(Space.s16)
        .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    /// "BHD 180.000 · Sakhir"
    private func voteSubtitle(_ venue: Venue) -> String {
        [venue.lammahCostText, venue.area].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Others are choosing again

    private var revoteWaiting: some View {
        let top = lammah.venueVoteCounts.first?.voterIds.count ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            LammahPlanBanner(title: "Waiting for \(names.list(lammah.pendingRevoteIds, firstNamesOnly: true)) to choose again")
            VStack(spacing: Space.s12) {
                ForEach(lammah.venueVoteCounts, id: \.venue.id) { option in
                    resultRow(option.venue, votes: option.voterIds.count, top: top)
                }
            }
            if isHost { progressCard }
        }
    }

    @ViewBuilder
    private var revotePopup: some View {
        LammahPopupHeader(title: "It's a tie",
                          message: "\(names.list(outsiders, firstNamesOnly: true)) voted for other places. Ask them to choose between the tied places?")
        Button {
            Task {
                if await run(success: "They've been asked to choose again.",
                             { try await $0.askToVoteAgain(lammah.id) }) { showPopup = false }
            }
        } label: {
            if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
            else { Text("Ask them to vote again") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(isWorking)
        Button("Choose") { declinedRevote = true }
            .buttonStyle(.benah(.secondary))
            .disabled(isWorking)
    }

    // MARK: - Vote closed (only a tie reaches here: a clear winner is confirmed by the app)

    /// A tie is waiting for the host's choice.
    private var hasDecision: Bool { isHost && !tied.isEmpty }

    private var closedVote: some View {
        let top = lammah.venueVoteCounts.first?.voterIds.count ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            if !isHost {
                LammahPlanBanner(title: "\(names.name(lammah.hostId)) is deciding")
            }
            VStack(spacing: Space.s12) {
                ForEach(lammah.venueVoteCounts, id: \.venue.id) { option in
                    resultRow(option.venue, votes: option.voterIds.count, top: top)
                }
            }
        }
    }

    private func resultRow(_ venue: Venue, votes: Int, top: Int) -> some View {
        let isLeader = votes > 0 && votes == top
        return VStack(alignment: .leading, spacing: Space.s12) {
            NavigationLink {
                LammahPlaceDetailsView(lammah: lammah, venue: venue)
            } label: {
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .pin)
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
            ProgressView(value: Double(votes), total: Double(max(top, 1)))
                .tint(isLeader ? Color.benah.lammahSolid : Color.benah.borderStrong)
                .accessibilityHidden(true)
        }
        .padding(Space.s12)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    @ViewBuilder
    private var tiePopup: some View {
        LammahPopupHeader(title: nobodyPicked ? "Nobody picked a place" : "It's a tie",
                          message: "Choose one of these locations, or edit the locations.")
        ForEach(tied) { venue in
            Button { tiePick = venue.id } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(voteSubtitle(venue))
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: Space.s8)
                    RadioView(isSelected: tiePick == venue.id)
                }
                .padding(Space.s12)
                .background(tiePick == venue.id ? Color.benah.lammahTint : Color.benah.bgSunken,
                            in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(tiePick == venue.id ? .isSelected : [])
        }
        Button {
            Task { await confirm() }
        } label: {
            if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
            else { Text("Choose") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(tiePick == nil || isWorking)
        Button("Edit locations") {
            showPopup = false
            showEditPlaces = true
        }
        .buttonStyle(.benah(.secondary))
        .disabled(isWorking)
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if !tied.isEmpty {
            // The pop-up was closed: open it again.
            if isHost {
                BottomActionBar {
                    Button("Choose") { showPopup = true }
                        .buttonStyle(.benah(.primary))
                }
            }
        } else if lammah.isVenueVoteOpen && waitingForRevote {
            if isHost {
                BottomActionBar {
                    Button("Choose") {
                        Task { await run { try await $0.stopWaitingForRevote(lammah.id) } }
                    }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isWorking)
                }
            }
        } else if lammah.isVenueVoteOpen {
            if !iSkipped { BottomActionBar {
                Button {
                    Task { await vote() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(myVote == nil ? "Submit my vote" : "Change my vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(selectedId == nil || selectedId == myVote || isWorking)
            } }
        } else if isHost && lammah.venues.count >= 2 {
            BottomActionBar {
                Button {
                    Task { await openVote() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Open a vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
            }
        } else if isHost && lammah.venues.count == 1 {
            // One location needs no vote.
            BottomActionBar {
                Button {
                    showSingleSubmit = true
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Submit") }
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

    /// Saves my vote. I stay on the page and can change it until voting is over.
    private func vote() async {
        guard let selectedId, let myId else { return }
        let venueId: String? = selectedId == Self.noVote ? nil : selectedId
        if let venueId, lammah.wouldCauseVenueTie(myId, voting: venueId) {
            showWouldTie = true
            return
        }
        await run(success: "Your vote is in.") { try await $0.voteVenue(lammah.id, venueId: venueId) }
    }

    private func confirm() async {
        guard let venue = tied.first(where: { $0.id == tiePick }) else { return }
        await goWith(venue)
    }

    private func delete(_ venue: Venue) async {
        guard let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await LammahService(store: session.store, me: me).removeVenue(lammah.id, venueId: venue.id)
            if selectedId == venue.id { selectedId = nil }
            toasts.show("\(venue.name) deleted.", tone: .success, reduceMotion: reduceMotion)
            await refresh()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func goWith(_ venue: Venue) async {
        let title = lammah.title
        let count = lammah.memberCount
        guard await run({ try await $0.confirmVenue(lammah.id, venueId: venue.id) }) else { return }
        showPopup = false
        // The screen switches to the plan by itself, so the dialog is kept outside this view.
        LammahDateConfirmedNotice.shared.current = LammahDateConfirmedNotice.Notice(
            lammahId: lammah.id,
            heading: "Place confirmed",
            message: "\(title) is at \(venue.name). All \(count) members have been notified. Everything is set. See the plan.")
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
