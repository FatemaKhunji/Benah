// LammahDateVoteView.swift
// Figma: VoteOnADate, VoteResults, PlaceFirst-DateVote, PlaceFirst-VoteResults,
//        LammahHome-DateVoteOpen, DateConfirmed (all _GhufranShehab_202406259)
// Task: L5 · Vote on a date
//
// Shown inside LammahDetailView while the Lammah is in the date vote. The place vote
// (LammahVenueView) works the same way.
//   Time vote: when one day suits everyone at different times, the same page asks for the time.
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
    /// My choice would cause a tie (last voter).
    @State private var showWouldTie = false
    /// A day or time I'm about to choose although I didn't say I'm free then.
    @State private var unsuitable: LammahUnsuitableChoice?

    /// The time I tapped but haven't submitted yet.
    @State private var selectedTime: DayPart?

    private var myId: String? { session.currentUser?.id }
    private var isTimeVote: Bool { lammah.timeVoteDay != nil }
    private var myTime: DayPart? { myId.flatMap { lammah.timeVotes?[$0] }.flatMap(DayPart.init(rawValue:)) }
    private var pendingTime: DayPart? { selectedTime ?? myTime }
    private var isHost: Bool { lammah.isHost(myId) }
    /// The host hasn't voted yet, so can't move on.
    private var iStillVote: Bool { myId.map(lammah.waitingForDateVote.contains) ?? false }
    /// The vote closed before anyone voted.
    private var nobodyVoted: Bool { isTimeVote ? (lammah.timeVotes ?? [:]).isEmpty : lammah.dateVotes.isEmpty }
    private var iVote: Bool { myId.map(lammah.votesOnDate) ?? false }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: Date? { myId.flatMap { lammah.dateVotes[$0] } }
    private var pending: Date? { selected ?? myVote }
    private var iAmUnavailable: Bool { myId.map { lammah.unavailable.contains($0) } ?? false }
    private var tiedDays: [Date] { lammah.dateVoteTieDays }
    /// I said "Not sure yet": no voting, I wait for the result.
    private var iSkipped: Bool { myId.map { lammah.skipped.contains($0) } ?? false }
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
                if isTimeVote { timeVote } else if lammah.isDateVoteClosed { closedVote } else { openVote }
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
            if isTimeVote { timeTiePopup }
            else if !outsiders.isEmpty && !declinedRevote { revotePopup } else { tiePopup }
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
        .task(id: lammah.timeVoteTie) { if isTimeVote { showPopup = hasDecision } }
        .task(id: iMustRevote) { showPickAgain = iMustRevote }
        .lammahPopup(isPresented: $showWouldTie) {
            LammahPopupHeader(title: "Please choose another option",
                              message: "You're the last to vote, and this choice would cause a tie.")
            Button("OK") { showWouldTie = false }
                .buttonStyle(.benah(.primary))
        }
        .lammahUnsuitableAlert($unsuitable)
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

    // MARK: - Vote open

    private var openVote: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("Vote on a date")
            LammahJoinCode(lammah: lammah)
            LammahChosenPlaceCard(lammah: lammah)
            if iAmUnavailable {
                LammahPlanBanner(title: "You told the group none of the days work", tone: .warning)
            } else if iSkipped {
                LammahPlanBanner(title: "You're not voting",
                                 message: "You'll be told when the date is decided.")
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
        let voters = lammah.dateVoterIds
        let done = voters.filter { lammah.hasVotedOnDate($0) && !lammah.needsRevote($0) }.count
        let waitingOthers = lammah.waitingForDateVote.filter { $0 != myId }
        let awaited = waitingOthers + lammah.awaitedInvitedIds
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                Text("\(done) of \(voters.count) voted")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: 0)
                if !awaited.isEmpty && !lammah.isDateVoteClosed {
                    LammahMoveOnButton(waiting: awaited, action: "voted",
                                       outcome: "The vote will close with the votes you have. If there's a tie, you choose.",
                                       blockedBy: iStillVote ? "Add your vote first" : nil,
                                       isBusy: isWorking) { await moveOn() }
                }
            }
            ProgressView(value: Double(done), total: Double(max(voters.count, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                let listed = lammah.memberIds.filter(lammah.votesOnDate)
                ForEach(Array(listed.enumerated()), id: \.element) { index, id in
                    voterRow(id)
                        .overlay(alignment: .bottom) { if index < listed.count - 1 { Divider() } }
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
        let voted = lammah.hasVotedOnDate(id) && !lammah.needsRevote(id)
        let isSkipping = lammah.skipped.contains(id)
        let isPassedOver = !voted && lammah.passedOver.contains(id)
        let badge = isUnavailable ? "Can't make it" : (isSkipping ? "Not voting"
            : (voted ? "Voted" : (isPassedOver ? "No vote" : "Waiting")))
        return LammahPlanMemberRow(userId: id, myId: myId, badge: badge,
                                   tone: isUnavailable || isSkipping || isPassedOver ? .neutral : (voted ? .success : .warning))
            .padding(.vertical, Space.s8)
    }

    // MARK: - Vote closed (only a tie reaches here: a clear winner is confirmed by the app)

    private var closedVote: some View {
        let options = lammah.dateVoteOptions
        let maxVotes = options.first?.votes ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            heading(nobodyVoted ? "Nobody voted" : "It's a tie")
            LammahJoinCode(lammah: lammah)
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

    // MARK: - Vote on the time

    private var timeVote: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading(!lammah.isDateVoteClosed ? "Vote on a time" : nobodyVoted ? "Nobody voted" : "It's a tie")
            if let day = lammah.timeVoteDay {
                Text("The day is \(day.lammahLongDay). Which time is best?")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            LammahJoinCode(lammah: lammah)
            LammahChosenPlaceCard(lammah: lammah)
            if lammah.isDateVoteClosed && !isHost {
                LammahPlanBanner(title: "\(names.name(lammah.hostId)) is deciding")
            }
            if iSkipped && !isHost {
                LammahPlanBanner(title: "You're not voting",
                                 message: "You'll be told when the time is decided.")
            } else {
                VStack(spacing: Space.s12) {
                    ForEach(lammah.timeOptions, id: \.self) { part in timeRow(part) }
                }
            }
            if isHost {
                progressCard
                if !lammah.isDateVoteClosed {
                    Text("Don't want to wait? Choose the time yourself.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    Button("Choose") { askToChoose(pendingTime) }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(pendingTime == nil || isWorking)
                }
            }
        }
    }

    private func timeRow(_ part: DayPart) -> some View {
        let isOn = !lammah.isDateVoteClosed && pendingTime == part
        return Button { selectedTime = part } label: {
            HStack(spacing: Space.s12) {
                Text(part.name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: Space.s8)
                voteCount(lammah.timeVoters(part).count)
                if !lammah.isDateVoteClosed { RadioView(isSelected: isOn) }
            }
            .padding(Space.s12)
            .background(isOn ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(lammah.isDateVoteClosed)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private var timeTiePopup: some View {
        LammahPopupHeader(title: nobodyVoted ? "Nobody voted" : "It's a tie", message: "Choose one of these times.")
        ForEach(lammah.timeVoteTie, id: \.self) { part in
            Button(part.name) { askToChoose(part) }
                .buttonStyle(.benah(.secondary))
                .disabled(isWorking)
        }
    }

    // MARK: - Pop-up

    /// A tie is waiting for the host's choice.
    private var hasDecision: Bool { isHost && (!tiedDays.isEmpty || !lammah.timeVoteTie.isEmpty) }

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
        Button("Choose") { declinedRevote = true }
            .buttonStyle(.benah(.secondary))
            .disabled(isWorking)
    }

    @ViewBuilder
    private var tiePopup: some View {
        LammahPopupHeader(title: nobodyVoted ? "Nobody voted" : "It's a tie", message: "Choose one of these days, or edit the free days.")
        ForEach(tiedDays, id: \.self) { day in
            let out = lammah.membersMissing(on: day)
            Button { tiePick = day } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lammah.dayAndTime(day))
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
            if let myId, let day = tiePick, lammah.dayDoesNotSuit(myId, day) {
                unsuitable = .day(day, confirm: "Choose") { await choose() }
            } else if let myId, let day = tiePick, let part = lammah.missedTime(myId, on: day) {
                unsuitable = .time(part, confirm: "Choose") { await choose() }
            } else {
                Task { await choose() }
            }
        } label: {
            if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
            else { Text("Choose") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(tiePick == nil || isWorking)
        Button("Edit free days") { changeDates() }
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

    /// "Fri 11 Dec" over its time, e.g. "Maghrib + Isha".
    private func optionText(_ day: Date) -> some View {
        let parts = lammah.leadingParts(on: day)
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
        return iVote && !iAmUnavailable && !iSkipped
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            if lammah.isDateVoteClosed {
                // The pop-up was closed: open it again.
                Button("Choose") { showPopup = true }
                    .buttonStyle(.benah(.primary))
            } else if waitingForRevote {
                Button("Choose") { Task { await stopWaiting() } }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isWorking)
            } else if isTimeVote {
                Button {
                    Task { await submitTime() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(myTime == nil ? "Submit my vote" : "Change my vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(pendingTime == nil || pendingTime == myTime || isWorking)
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

    private func submitTime() async {
        guard let myId, let part = pendingTime else { return }
        if lammah.wouldCauseTimeTie(myId, voting: part) {
            showWouldTie = true
            return
        }
        if let day = lammah.timeVoteDay, lammah.timeNotGiven(myId, part, on: day) {
            unsuitable = .time(part, confirm: "Vote for it") { await castTime(part) }
        } else {
            await castTime(part)
        }
    }

    private func castTime(_ part: DayPart) async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.voteTime(lammah.id, part: part)
            selectedTime = nil
            toasts.show("Your vote is in.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Host picks the time, confirming first when it isn't one they gave.
    private func askToChoose(_ part: DayPart?) {
        guard let part else { return }
        if let myId, let day = lammah.timeVoteDay, lammah.timeNotGiven(myId, part, on: day) {
            unsuitable = .time(part, confirm: "Choose") { await chooseTime(part) }
        } else {
            Task { await chooseTime(part) }
        }
    }

    private func chooseTime(_ part: DayPart?) async {
        guard let part, let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.chooseTime(lammah.id, part: part)
            showPopup = false
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func moveOn() async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.moveOnWithoutWaiting(lammah.id, from: .dateVote)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Saves my vote. I stay on the page and can change it until voting is over.
    private func submit() async {
        guard let myId, let day = pending else { return }
        if lammah.wouldCauseTie(myId, voting: day) {
            showWouldTie = true
        } else if lammah.dayDoesNotSuit(myId, day) {
            unsuitable = .day(day, confirm: "Vote for it") { await cast(day) }
        } else if let part = lammah.missedTime(myId, on: day) {
            unsuitable = .time(part, confirm: "Vote for it") { await cast(day) }
        } else {
            await cast(day)
        }
    }

    private func cast(_ day: Date) async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.voteDate(lammah.id, day: day)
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
                lammahId: lammah.id,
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
        /// The Lammah it is about: it shows on that Lammah's screen only.
        let lammahId: String
        let heading: String
        let message: String
    }

    var current: Notice?
}

private struct LammahDateConfirmedDialog: ViewModifier {
    let lammahId: String

    func body(content: Content) -> some View {
        content.overlay {
            if let notice = LammahDateConfirmedNotice.shared.current, notice.lammahId == lammahId {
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
    func lammahDateConfirmedDialog(_ lammahId: String) -> some View {
        modifier(LammahDateConfirmedDialog(lammahId: lammahId))
    }
}
