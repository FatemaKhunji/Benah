// LammahDateVoteView.swift
// Figma: VoteOnADate, VoteResults, PlaceFirst-DateVote, PlaceFirst-VoteResults,
//        LammahHome-DateVoteOpen, DateConfirmed, GroupVote-GoAheadOnSat28Nov (all _GhufranShehab_202406259)
// Task: L5 · Vote on a date, see the results, confirm the date
//
// Shown inside LammahDetailView while the Lammah is in the date vote.
//   Vote open:   pick one day (radio list) and "Submit my vote". Members can change their vote until
//                voting closes. The host can close voting early.
//   Vote closed: results with a bar per day, the favourite, and my vote. The host confirms a day
//                (default: the favourite; tap another row to choose it) or picks new dates.
//   Members marked unavailable (they said no day works): the "Go ahead without …?" group decision.
//
// After the host confirms, the Lammah moves on and the detail screen switches to the next step, so
// the "Date confirmed" dialog is kept in LammahDateConfirmedNotice. Put `.lammahDateConfirmedDialog()`
// once on the detail screen so it is still shown after the switch.

import SwiftUI

struct LammahDateVoteView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The day I tapped but haven't submitted yet.
    @State private var selected: Date?
    /// The day the host tapped to confirm (nil = the favourite).
    @State private var confirmDay: Date?
    @State private var isWorking = false
    @State private var showPickNew = false
    @State private var confirmClose = false

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: Date? { myId.flatMap { lammah.dateVotes[$0] } }
    private var pending: Date? { selected ?? myVote }
    private var iAmUnavailable: Bool { myId.map { lammah.unavailable.contains($0) } ?? false }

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
        .navigationTitle(lammah.isDateVoteClosed ? "Vote results" : "Vote on a date")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if showsBottomBar { bottomBar }
        }
        .sheet(isPresented: $showPickNew) {
            NavigationStack { LammahPickNewDatesView(lammah: lammah) }
                .toastHost()
        }
        .alert("Close voting now?", isPresented: $confirmClose) {
            Button("Close voting") { Task { await closeVoting() } }
            Button("Keep it open", role: .cancel) {}
        } message: {
            Text("Members who haven't voted yet won't be able to. Everyone will see the results.")
        }
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    // MARK: - Vote open

    private var openVote: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("Vote on a date",
                    myVote == nil ? "Pick the day that suits you best. You can change your vote until voting closes."
                                  : "Your vote is in. You can change it until voting closes.")
            if iAmUnavailable {
                LammahPlanBanner(title: "You told the group none of the days work",
                                 message: "You don't need to vote.", tone: .warning)
            } else {
                VStack(spacing: Space.s12) {
                    ForEach(lammah.candidateDates.sorted(), id: \.self) { day in optionRow(day) }
                }
            }
            progressCard
        }
    }

    private func optionRow(_ day: Date) -> some View {
        let isOn = pending == day
        return Button { selected = day } label: {
            HStack(spacing: Space.s12) {
                dateTile(day, highlighted: isOn)
                optionText(day)
                Spacer(minLength: Space.s8)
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

    private var progressCard: some View {
        let voters = lammah.votingMemberIds
        let done = voters.count - lammah.waitingForDateVote.count
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(done) of \(voters.count) voted")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            ProgressView(value: Double(done), total: Double(max(voters.count, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            if !lammah.waitingForDateVote.isEmpty {
                Text("Waiting for \(names.list(lammah.waitingForDateVote, firstNamesOnly: true))")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                    voterRow(id)
                        .overlay(alignment: .bottom) { if index < lammah.memberIds.count - 1 { Divider() } }
                }
            }
        }
        .benahCard()
    }

    private func voterRow(_ id: String) -> some View {
        let isUnavailable = lammah.unavailable.contains(id)
        let voted = lammah.dateVotes[id] != nil
        return LammahPlanMemberRow(userId: id, myId: myId,
                                   badge: isUnavailable ? "Can't make it" : (voted ? "Voted" : "Waiting"),
                                   tone: isUnavailable ? .neutral : (voted ? .success : .warning))
            .padding(.vertical, Space.s8)
    }

    // MARK: - Vote closed

    private var closedVote: some View {
        let options = lammah.dateVoteOptions
        let voters = lammah.votingMemberIds
        let voted = voters.count - lammah.waitingForDateVote.count
        let maxVotes = options.first?.votes ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            StatusBadge("Voting closed · \(voted) of \(voters.count) voted", tone: .info)
            Text(headline(options))
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: Space.s12) {
                ForEach(options) { option in resultRow(option, maxVotes: maxVotes) }
            }
            if let myVote {
                LammahPlanBanner(title: "Your vote: \(myVote.lammahShortDay).", tone: .info)
            }
            if !lammah.unavailable.isEmpty { groupDecision }
            if !isHost {
                LammahPlanBanner(title: "Waiting for \(names.firstName(lammah.hostId)) to confirm the date",
                                 message: "You'll get a notification as soon as it's confirmed.", tone: .info)
            } else if lammah.unavailable.isEmpty {
                Text("Tap a day to choose a different one before you confirm.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private func headline(_ options: [DateVoteOption]) -> String {
        guard let top = options.first, top.votes > 0 else { return "Nobody voted" }
        if options.count > 1, options[1].votes == top.votes { return "It's a tie" }
        return "\(top.day.lammahShortDay) is the favourite"
    }

    /// The day the host is about to confirm: the one tapped, else the favourite.
    private var chosenDay: Date? { confirmDay ?? lammah.leadingDate ?? lammah.dateVoteOptions.first?.day }

    private func resultRow(_ option: DateVoteOption, maxVotes: Int) -> some View {
        let isLeader = option.votes > 0 && option.votes == maxVotes
        let isChosen = isHost && chosenDay == option.day
        let row = VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                dateTile(option.day, highlighted: isLeader)
                optionText(option.day)
                Spacer(minLength: Space.s8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(option.votes) \(option.votes == 1 ? "vote" : "votes")")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    if myVote == option.day {
                        Text("Your vote").benahFont(.caption).foregroundStyle(Color.benah.lammah)
                    }
                }
                if isHost { RadioView(isSelected: isChosen) }
            }
            ProgressView(value: Double(option.votes), total: Double(max(maxVotes, 1)))
                .tint(isLeader ? Color.benah.lammahSolid : Color.benah.borderStrong)
                .accessibilityHidden(true)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isChosen ? Color.benah.lammahTint : Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(isChosen ? Color.benah.lammahSolid : Color.benah.borderDefault,
                              lineWidth: isChosen ? 1.5 : 1)
        }
        return Group {
            if isHost {
                Button { confirmDay = option.day } label: { row.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
            } else {
                row
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Group decision (some members can't make any day)

    private var groupDecision: some View {
        let voters = lammah.votingMemberIds
        let answers = lammah.goAhead
        let agree = voters.filter { answers[$0] == .agree }.count
        let disagree = voters.filter { answers[$0] == .disagree }.count
        let waiting = voters.count - agree - disagree
        let mine = myId.flatMap { answers[$0] }
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("Go ahead without \(names.list(lammah.unavailable, firstNamesOnly: true))?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if iAmUnavailable {
                Text("You can't make any of the days, so the others will decide.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            } else {
                Text("Your answer")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                HStack(spacing: Space.s8) {
                    BenahChip("Agree", isSelected: mine == .agree) { Task { await answer(.agree) } }
                    BenahChip("Disagree", isSelected: mine == .disagree) { Task { await answer(.disagree) } }
                }
            }
            HStack(spacing: 0) {
                countCell("Agree", agree)
                Divider()
                countCell("Waiting", waiting)
                Divider()
                countCell("Disagree", disagree)
            }
            .frame(height: 64)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            VStack(spacing: 0) {
                ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                    answerRow(id, answers: answers)
                        .overlay(alignment: .bottom) { if index < lammah.memberIds.count - 1 { Divider() } }
                }
            }
            .padding(.horizontal, Space.s16)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            if waiting == 0 {
                LammahPlanBanner(title: "Everyone who can come has answered",
                                 message: "\(agree) agree, \(disagree == 0 ? "nobody disagrees" : "\(disagree) disagree"). "
                                     + (isHost ? "You decide: confirm the date or pick new dates."
                                               : "The host will decide."),
                                 tone: .warning)
            }
        }
    }

    private func countCell(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
            Text(title).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func answerRow(_ id: String, answers: [String: GoAheadAnswer]) -> some View {
        var badge = "Waiting"
        var tone: BadgeTone = .warning
        if lammah.unavailable.contains(id) {
            badge = "Informed · unavailable"
            tone = .neutral
        } else if let answer = answers[id] {
            badge = answer == .agree ? "Agree" : "Disagree"
            tone = answer == .agree ? .success : .danger
        }
        return LammahPlanMemberRow(userId: id, myId: myId, badge: badge, tone: tone)
            .padding(.vertical, Space.s12)
    }

    // MARK: - Shared pieces

    private func heading(_ text: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(text)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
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

    /// "Fri 11 Dec" over "Maghrib – Isha · 6:00 – 11:00 pm · 5 hours".
    private func optionText(_ day: Date) -> some View {
        let shared = lammah.sharedParts(on: day)
        let parts = shared.isEmpty ? lammah.offeredParts(on: day) : shared
        let hours = Lammah.hoursText(parts).map { " · \($0)" } ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            Text(day.lammahShortDay)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(parts.summary + hours)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.leading)
        }
    }

    // MARK: - Bottom bar

    private var showsBottomBar: Bool {
        if lammah.isDateVoteClosed { return isHost }
        return !iAmUnavailable || isHost
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            if lammah.isDateVoteClosed {
                Button {
                    Task { await confirm() }
                } label: {
                    if isWorking {
                        ProgressView().tint(Color.benah.textOnBrand)
                    } else if let day = chosenDay {
                        Text(lammah.unavailable.isEmpty ? "Confirm \(day.lammahShortDay)" : "Create Lammah on \(day.lammahShortDay)")
                    } else {
                        Text("Confirm date")
                    }
                }
                .buttonStyle(.benah(.primary))
                .disabled(chosenDay == nil || isWorking)
                Button("Pick new dates") { showPickNew = true }
                    .buttonStyle(.benah(.tertiary))
                    .disabled(isWorking)
            } else {
                if !iAmUnavailable {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isWorking {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(myVote == nil ? "Submit my vote" : "Update my vote")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(pending == nil || pending == myVote || isWorking)
                }
                if isHost {
                    Button("Close voting now") { confirmClose = true }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isWorking)
                }
            }
        }
    }

    // MARK: - Saving

    private func makeService() -> LammahService? {
        session.currentUser.map { LammahService(store: session.store, me: $0) }
    }

    private func submit() async {
        guard let service = makeService(), let day = pending else { return }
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

    private func closeVoting() async {
        guard let service = makeService() else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.closeDateVote(lammah.id)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func answer(_ answer: GoAheadAnswer) async {
        guard let service = makeService() else { return }
        do {
            try await service.answerGoAhead(lammah.id, answer)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func confirm() async {
        guard let service = makeService(), let day = chosenDay else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.confirmDate(lammah.id, day: day)
            // The screen switches to the next step by itself, so the dialog is kept outside this view.
            LammahDateConfirmedNotice.shared.current = LammahDateConfirmedNotice.Notice(
                lammahTitle: lammah.title,
                dayText: day.lammahLongDay,
                memberCount: lammah.memberIds.count,
                choosesPlaceNext: lammah.confirmedVenueId == nil)
            toasts.show("Date confirmed. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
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
        let lammahTitle: String
        let dayText: String
        let memberCount: Int
        let choosesPlaceNext: Bool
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
                        Text("Date confirmed")
                            .benahFont(.title2)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text("\(notice.lammahTitle) is on \(notice.dayText). All \(notice.memberCount) members have been notified. "
                             + (notice.choosesPlaceNext ? "Next, choose where to meet." : "Everything is set. See the plan."))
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
