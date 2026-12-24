// LammahDateVoteView.swift
// Figma: VoteOnADate, VoteResults, PlaceFirst-DateVote, PlaceFirst-VoteResults,
//        LammahHome-DateVoteOpen, DateConfirmed, GroupVote-GoAheadOnSat28Nov (all _GhufranShehab_202406259)
// Task: L5 · Vote on a date
//
// Shown inside LammahDetailView while the Lammah is in the date vote. The place vote
// (LammahVenueView) works the same way.
//   Everyone: pick one day; the number of votes sits next to each day. After submitting you are
//             taken back to the list; open the Lammah again to change your vote.
//   Host:     also sees who has voted, and can remind people who haven't.
//   When everyone has voted the day with the most votes is confirmed by the app. Only on a
//   tie does the host choose between the tied days ("Confirm") or pick new dates.

import SwiftUI

struct LammahDateVoteView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The day I tapped but haven't submitted yet.
    @State private var selected: Date?
    /// The tied day the host tapped to confirm.
    @State private var confirmDay: Date?
    @State private var isWorking = false
    @State private var showPickNew = false
    @State private var showReminder = false

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var myVote: Date? { myId.flatMap { lammah.dateVotes[$0] } }
    private var pending: Date? { selected ?? myVote }
    private var iAmUnavailable: Bool { myId.map { lammah.unavailable.contains($0) } ?? false }
    private var tiedDays: [Date] { lammah.dateVoteTieDays }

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
        .sheet(isPresented: $showPickNew) {
            NavigationStack { LammahPickNewDatesView(lammah: lammah) }
                .toastHost()
        }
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
            if iAmUnavailable {
                LammahPlanBanner(title: "You told the group none of the days work", tone: .warning)
            } else {
                VStack(spacing: Space.s12) {
                    ForEach(lammah.candidateDates.sorted(), id: \.self) { day in optionRow(day) }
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
        let voted = lammah.dateVotes[id] != nil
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
            heading(tiedDays.isEmpty ? "Vote results" : "It's a tie")
            VStack(spacing: Space.s12) {
                ForEach(options) { option in resultRow(option, maxVotes: maxVotes) }
            }
            if !lammah.unavailable.isEmpty && !tiedDays.isEmpty { groupDecision }
        }
    }

    /// The day the host is about to confirm: the one tapped, else the first tied day.
    private var chosenDay: Date? { confirmDay ?? tiedDays.first ?? lammah.leadingDate }

    private func resultRow(_ option: DateVoteOption, maxVotes: Int) -> some View {
        let isLeader = option.votes > 0 && option.votes == maxVotes
        // The host picks among the tied days only.
        let canPick = isHost && (tiedDays.isEmpty || tiedDays.contains(option.day))
        let isChosen = canPick && chosenDay == option.day
        let row = VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                dateTile(option.day, highlighted: isLeader)
                optionText(option.day)
                Spacer(minLength: Space.s8)
                voteCount(option.votes)
                if canPick { RadioView(isSelected: isChosen) }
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
            if canPick {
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
            if !iAmUnavailable {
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

    /// "Fri 11 Dec" over "Maghrib – Isha · 6:00 – 11:00 pm · 5 hours".
    private func optionText(_ day: Date) -> some View {
        let shared = lammah.sharedParts(on: day)
        let parts = shared.isEmpty ? lammah.offeredParts(on: day) : shared
        let hours = Lammah.hoursText(parts).map { " · \($0)" } ?? ""
        return VStack(alignment: .leading, spacing: 2) {
            Text(day.lammahShortDay)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            if parts.isTimeSet {
                Text(parts.summary + hours)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    // MARK: - Bottom bar

    private var showsBottomBar: Bool {
        if lammah.isDateVoteClosed { return isHost }
        return !iAmUnavailable
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            if lammah.isDateVoteClosed {
                // Host, tie only: choose one of the tied days.
                Button {
                    Task { await confirm() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Confirm") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(chosenDay == nil || isWorking)
                // New dates only help when some day doesn't suit everyone.
                if !lammah.everyDateOnVoteWorksForEveryone {
                    Button("Pick new dates") { showPickNew = true }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isWorking)
                }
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

    /// Saves my vote and takes me back to the list. Opening the Lammah again shows my vote,
    /// and I can change it there until voting is over.
    private func submit() async {
        guard let service = makeService(), let day = pending else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.voteDate(lammah.id, day: day)
            selected = nil
            toasts.show("Your vote is in.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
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
