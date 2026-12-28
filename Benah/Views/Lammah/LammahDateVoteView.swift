// LammahDateVoteView.swift
// Figma: VoteOnADate, VoteResults, PlaceFirst-DateVote, PlaceFirst-VoteResults,
//        LammahHome-DateVoteOpen, DateConfirmed (all _GhufranShehab_202406259)
// Task: L5 · Vote on a date
//
// Shown inside LammahDetailView while the Lammah is in the date vote. The place vote
// (LammahVenueView) works the same way.
//   Everyone: pick one day; the number of votes sits next to each day. You stay on the page
//             after submitting and can change your vote until voting is over.
//   Host:     also sees who has voted, and can remind people who haven't.
//   When everyone has voted the day with the most votes is confirmed by the app. On a tie a
//   pop-up asks the host to go with one of the tied days or change the dates. That is the
//   host's decision alone, even when the day doesn't suit everyone.

import SwiftUI

struct LammahDateVoteView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The day I tapped but haven't submitted yet.
    /// The host said no to asking people to vote again, so the choice pop-up shows.
    @State private var declinedRevote = false
    @State private var showPickAgain = false
    @State private var selected: Date?
    /// The tied day the host tapped in the pop-up.
    @State private var tiePick: Date?
    @State private var showPopup = false
    @State private var isWorking = false
    @State private var showEditDates = false
    @State private var showReminder = false
    /// Why my vote can't go in as it is (last voter).
    @State private var lastVote: LastVote?
    /// The day I'm about to vote for although I didn't say I'm free.
    @State private var unsuitableDay: Date?
    @State private var showLeave = false

    private enum LastVote { case pickAnother, onlyLeader }

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: Date? { myId.flatMap { lammah.dateVotes[$0] } }
    private var pending: Date? { selected ?? myVote }
    private var iAmUnavailable: Bool { myId.map { lammah.unavailable.contains($0) } ?? false }
    private var tiedDays: [Date] { lammah.dateVoteTieDays }
    /// Members who voted outside the tie and can still be asked.
    private var outsiders: [String] { lammah.dateTieOutsiders }
    private var iMustRevote: Bool { myId.map(lammah.needsRevote) ?? false }
    /// Others are choosing again, so there's nothing for me to do.
    private var waitingForRevote: Bool { !lammah.pendingRevoteIds.isEmpty && !iMustRevote }
    /// The days I can pick from.
    private var optionDays: [Date] { (iMustRevote ? lammah.revoteDays ?? [] : lammah.candidateDates).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                if lammah.isDateVoteClosed { closedVote } else { openVote }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(lammah.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if showsBottomBar { bottomBar }
        }
        .fullScreenCover(isPresented: $showEditDates) {
            LammahEditDatesView(lammah: lammah)
        }
        .lammahPopup(isPresented: $showPopup) {
            if !outsiders.isEmpty && !declinedRevote { revotePopup } else { tiePopup }
        }
        .lammahPopup(isPresented: $showPickAgain) {
            LammahPopupHeader(title: "Please choose again",
                              message: "There's a tie. Pick one of the tied days.")
            Button("Choose") { showPickAgain = false }
                .buttonStyle(.benah(.primary))
        }
        .task(id: tiedDays) {
            declinedRevote = false
            showPopup = hasDecision
        }
        .task(id: iMustRevote) { showPickAgain = iMustRevote }
        // Two options and the only one I may choose doesn't suit me: say so straight away.
        .task(id: forcedDay) { if forcedDay != nil { lastVote = .onlyLeader } }
        .lammahPopup(isPresented: Binding(get: { lastVote != nil }, set: { if !$0 { lastVote = nil } })) {
            lastVotePopup
        }
        .alert("This date doesn't suit you",
               isPresented: Binding(get: { unsuitableDay != nil }, set: { if !$0 { unsuitableDay = nil } }),
               presenting: unsuitableDay) { day in
            Button("Vote for it") { Task { await cast(day) } }
            Button("Cancel", role: .cancel) {}
        } message: { day in
            Text("You didn't say you're free on \(day.lammahShortDay). Vote for it anyway?")
        }
        .sheet(isPresented: $showLeave) { LammahLeaveSheet(lammah: lammah) }
        .sheet(isPresented: $showReminder) {
            LammahReminderSheet(people: lammah.waitingForDateVote.filter { $0 != myId }, action: "voted") {
                await sendReminder()
            }
        }
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    private func votes(for day: Date) -> Int {
        lammah.dateVoteOptions.first { BenahTime.startOfDay($0.day) == BenahTime.startOfDay(day) }?.votes ?? 0
    }

    // MARK: - The last vote

    /// With two options, the one day I can still vote for without causing a tie.
    private var onlyAllowedDay: Date? {
        guard let myId, optionDays.count == 2 else { return nil }
        let allowed = optionDays.filter { !lammah.wouldCauseTie(myId, voting: $0) }
        return allowed.count == 1 ? allowed.first : nil
    }

    /// `onlyAllowedDay` when it doesn't suit me.
    private var forcedDay: Date? {
        guard let myId, let day = onlyAllowedDay, lammah.dayDoesNotSuit(myId, day) else { return nil }
        return day
    }

    @ViewBuilder
    private var lastVotePopup: some View {
        if lastVote == .onlyLeader, let day = onlyAllowedDay, let myId {
            let suits = !lammah.dayDoesNotSuit(myId, day)
            LammahPopupHeader(
                title: "You can't cause a tie",
                message: suits
                    ? "You're the last to vote. Vote for \(day.lammahShortDay), which is in the lead, or leave."
                    : "You're the last to vote, so you can only go with \(day.lammahShortDay), which is in the lead. That day doesn't suit you. Do you want to stay or leave?")
            Button(suits ? "Vote for \(day.lammahShortDay)" : "Stay and go with \(day.lammahShortDay)") {
                lastVote = nil
                Task { await cast(day, staying: !suits) }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isWorking)
            Button("Leave the Lammah") {
                lastVote = nil
                showLeave = true
            }
            .buttonStyle(.benah(.destructive))
        } else {
            LammahPopupHeader(title: "Please choose another option",
                              message: "You're the last to vote, and this choice would cause a tie.")
            Button("Choose again") { lastVote = nil }
                .buttonStyle(.benah(.primary))
        }
    }

    // MARK: - Vote open

    private var openVote: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("Vote on a date")
            LammahChosenPlaceCard(lammah: lammah)
            if iAmUnavailable {
                LammahPlanBanner(title: "You told the group none of the days work", tone: .warning)
            } else if waitingForRevote {
                LammahPlanBanner(title: "Waiting for \(names.list(lammah.pendingRevoteIds, firstNamesOnly: true)) to choose again")
                VStack(spacing: Space.s12) {
                    ForEach(lammah.dateVoteOptions) { option in
                        resultRow(option, maxVotes: lammah.dateVoteOptions.first?.votes ?? 0)
                    }
                }
            } else {
                if iMustRevote {
                    LammahPlanBanner(title: "It's a tie: choose again", tone: .warning)
                }
                VStack(spacing: Space.s12) {
                    ForEach(optionDays, id: \.self) { day in optionRow(day) }
                }
            }
            // Who has voted is for the host. Everyone else just sees the votes next to each day.
            if isHost { progressCard }
        }
    }

    /// A day to pick, with its number of votes next to it.
    private func optionRow(_ day: Date) -> some View {
        let isOn = pending == day
        return Button { selected = day } label: {
            HStack(spacing: Space.s12) {
                dateTile(day, highlighted: isOn)
                optionText(day)
                Spacer(minLength: Space.s8)
                voteCount(votes(for: day))
                RadioView(isSelected: isOn)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isOn ? Color.benah.lammahSolid : Color.benah.borderDefault,
                                  lineWidth: isOn ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func voteCount(_ count: Int) -> some View {
        Text("\(count) \(count == 1 ? "vote" : "votes")")
            .benahFont(.captionStrong)
            .foregroundStyle(Color.benah.textSecondary)
    }

    /// Host only: who has voted, and a reminder for the ones who haven't.
    private var progressCard: some View {
        let voters = lammah.votingMemberIds
        let done = voters.count - lammah.waitingForDateVote.count
        let waitingOthers = lammah.waitingForDateVote.filter { $0 != myId }
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(done) of \(voters.count) voted")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            ProgressView(value: Double(done), total: Double(max(voters.count, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                    voterRow(id)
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

    private func voterRow(_ id: String) -> some View {
        let isUnavailable = lammah.unavailable.contains(id)
        let voted = lammah.dateVotes[id] != nil && !lammah.needsRevote(id)
        return LammahPlanMemberRow(userId: id, myId: myId,
                                   badge: isUnavailable ? "Can't make it" : (voted ? "Voted" : "Waiting"),
                                   tone: isUnavailable ? .neutral : (voted ? .success : .warning))
            .padding(.vertical, Space.s8)
    }

    // MARK: - Vote closed (only a tie reaches here: a clear winner is confirmed by the app)

    private var closedVote: some View {
        let options = lammah.dateVoteOptions
        let maxVotes = options.first?.votes ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            heading("It's a tie")
            LammahChosenPlaceCard(lammah: lammah)
            if !isHost {
                LammahPlanBanner(title: "\(names.name(lammah.hostId)) is deciding")
            }
            VStack(spacing: Space.s12) {
                ForEach(options) { option in resultRow(option, maxVotes: maxVotes) }
            }
        }
    }

    private func resultRow(_ option: DateVoteOption, maxVotes: Int) -> some View {
        let isLeader = option.votes > 0 && option.votes == maxVotes
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                dateTile(option.day, highlighted: isLeader)
                optionText(option.day)
                Spacer(minLength: Space.s8)
                voteCount(option.votes)
            }
            ProgressView(value: Double(option.votes), total: Double(max(maxVotes, 1)))
                .tint(isLeader ? Color.benah.lammahSolid : Color.benah.borderStrong)
                .accessibilityHidden(true)
        }
        .padding(Space.s12)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Pop-up

    /// A tie is waiting for the host's choice.
    private var hasDecision: Bool { isHost && !tiedDays.isEmpty }

    @ViewBuilder
    private var revotePopup: some View {
        LammahPopupHeader(title: "It's a tie",
                          message: "\(names.list(outsiders, firstNamesOnly: true)) voted for other days. Ask them to choose between the tied days?")
        Button {
            Task { await askToVoteAgain() }
        } label: {
            if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
            else { Text("Ask them to vote again") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(isWorking)
        Button("No, I'll decide") { declinedRevote = true }
            .buttonStyle(.benah(.secondary))
            .disabled(isWorking)
    }

    @ViewBuilder
    private var tiePopup: some View {
        LammahPopupHeader(title: "It's a tie", message: "Go with one of these days, or change the dates.")
        ForEach(tiedDays, id: \.self) { day in
            let out = lammah.membersMissing(on: day)
            Button { tiePick = day } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.lammahShortDay)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(out.isEmpty ? "Suits everyone" : "Not confirmed by \(names.list(out, firstNamesOnly: true))")
                            .benahFont(.caption)
                            .foregroundStyle(out.isEmpty ? Color.benah.success : Color.benah.warning)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: Space.s8)
                    RadioView(isSelected: tiePick == day)
                }
                .padding(Space.s12)
                .background(tiePick == day ? Color.benah.lammahTint : Color.benah.bgSunken,
                            in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(tiePick == day ? .isSelected : [])
        }
        Button {
            Task { await choose() }
        } label: {
            if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
            else { Text("Go with this day") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(tiePick == nil || isWorking)
        Button("Change the dates") { changeDates() }
            .buttonStyle(.benah(.secondary))
            .disabled(isWorking)
    }

    private func changeDates() {
        showPopup = false
        showEditDates = true
    }

    // MARK: - Shared pieces

    private func heading(_ text: String) -> some View {
        Text(text)
            .benahFont(.title1)
            .foregroundStyle(Color.benah.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func dateTile(_ day: Date, highlighted: Bool) -> some View {
        VStack(spacing: 0) {
            Text(day.formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).inBahrain).uppercased())
                .benahFont(.labelS)
            Text(day.formatted(Date.FormatStyle.dateTime.day().inBahrain))
                .benahFont(.title2)
        }
        .foregroundStyle(highlighted ? Color.benah.textOnBrand : Color.benah.lammah)
        .frame(width: 48, height: 52)
        .background(highlighted ? Color.benah.lammahSolid : Color.benah.lammahTint,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }

    /// "Fri 11 Dec" over its time, e.g. "Night".
    private func optionText(_ day: Date) -> some View {
        let shared = lammah.sharedParts(on: day)
        let parts = shared.isEmpty ? lammah.offeredParts(on: day) : shared
        return VStack(alignment: .leading, spacing: 2) {
            Text(day.lammahShortDay)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            if parts.isTimeSet {
                Text(parts.summary)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    // MARK: - Bottom bar

    private var showsBottomBar: Bool {
        if lammah.isDateVoteClosed { return hasDecision }
        if waitingForRevote { return isHost }
        return !iAmUnavailable
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            if lammah.isDateVoteClosed {
                // The pop-up was closed: open it again.
                Button("Choose what to do") { showPopup = true }
                    .buttonStyle(.benah(.primary))
            } else if waitingForRevote {
                Button("Stop waiting and choose") { Task { await stopWaiting() } }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isWorking)
            } else {
                Button {
                    Task { await submit() }
                } label: {
                    if isWorking {
                        ProgressView().tint(Color.benah.textOnBrand)
                    } else {
                        Text(myVote == nil ? "Submit my vote" : "Change my vote")
                    }
                }
                .buttonStyle(.benah(.primary))
                .disabled(pending == nil || pending == myVote || isWorking)
            }
        }
    }

    // MARK: - Saving

    private func makeService() -> LammahService? {
        session.currentUser.map { LammahService(store: session.store, me: $0) }
    }

    /// Saves my vote. I stay on the page and can change it until voting is over.
    private func submit() async {
        guard let myId, let day = pending else { return }
        if lammah.wouldCauseTie(myId, voting: day) {
            lastVote = onlyAllowedDay == nil ? .pickAnother : .onlyLeader
        } else if lammah.dayDoesNotSuit(myId, day) {
            if forcedDay != nil { lastVote = .onlyLeader } else { unsuitableDay = day }
        } else {
            await cast(day)
        }
    }

    private func cast(_ day: Date, staying: Bool = false) async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.voteDate(lammah.id, day: day)
            if staying { try await service.stayDespiteDate(lammah.id) }
            selected = nil
            toasts.show("Your vote is in.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func askToVoteAgain() async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.askToVoteAgain(lammah.id)
            showPopup = false
            toasts.show("They've been asked to choose again.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func stopWaiting() async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.stopWaitingForRevote(lammah.id)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func sendReminder() async -> Bool {
        guard let service = makeService() else { return false }
        do {
            let count = try await service.remindToVote(lammah.id)
            toasts.show("Reminder sent to \(count) \(count == 1 ? "person" : "people").",
                        tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }

    private func choose() async {
        guard let service = makeService(), let day = tiePick else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.chooseTiedDay(lammah.id, day: day)
            showPopup = false
            // The screen switches to the next step by itself, so the dialog is kept outside this view.
            let next = lammah.confirmedVenueId == nil ? "Next, choose where to meet." : "Everything is set. See the plan."
            LammahDateConfirmedNotice.shared.current = LammahDateConfirmedNotice.Notice(
                heading: "Date confirmed",
                message: "\(lammah.title) is on \(day.lammahLongDay). All \(lammah.memberIds.count) members have been notified. \(next)")
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - "Date confirmed" dialog (Figma DateConfirmed)

/// What the dialog says. Kept here (not in the vote screen) because the vote screen disappears
/// as soon as the date is confirmed.
@Observable
@MainActor
final class LammahDateConfirmedNotice {
    static let shared = LammahDateConfirmedNotice()

    struct Notice: Equatable {
        let heading: String
        let message: String
    }

    var current: Notice?
}

private struct LammahDateConfirmedDialog: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay {
            if let notice = LammahDateConfirmedNotice.shared.current {
                ZStack {
                    Color.benah.backdrop
                        .ignoresSafeArea()
                        .onTapGesture { LammahDateConfirmedNotice.shared.current = nil }
                    VStack(spacing: Space.s16) {
                        BenahIconView(.check, size: 28)
                            .foregroundStyle(Color.benah.success)
                            .frame(width: 64, height: 64)
                            .background(Color.benah.successTint, in: Circle())
                        Text(notice.heading)
                            .benahFont(.title2)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(notice.message)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                            .multilineTextAlignment(.center)
                        Button("Done") { LammahDateConfirmedNotice.shared.current = nil }
                            .buttonStyle(.benah(.primary))
                    }
                    .padding(Space.s24)
                    .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
                    .padding(.horizontal, Space.s24)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: LammahDateConfirmedNotice.shared.current)
    }
}

extension View {
    /// Shows the "Date confirmed" dialog after the host confirms a date. Put it once on the detail screen.
    func lammahDateConfirmedDialog() -> some View { modifier(LammahDateConfirmedDialog()) }
}
