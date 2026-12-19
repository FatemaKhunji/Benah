// LammahAvailabilityView.swift
// Figma: AvailabilityCalendar, ReviewAvailability, PlaceFirst-MemberAvailability,
//        LammahHome-DateResultsReady, LammahHome-WaitingForOthers (all _GhufranShehab_202406259)
// Task: L3 · Share my free days (people first), and the host choosing the days to vote on
//
// Shown inside LammahDetailView while the Lammah is collecting availability.
//   Member: tap the days I can make on the calendar (only the days the host offered), change the
//           parts of a day with the pencil, then "Save my days". "None of these days work" tells
//           the group so nobody waits for my vote. After saving I see who has answered, and can
//           change my days until the host opens the vote.
//   Host:   the same, plus "Send a reminder" to people who haven't shared, and "Start the vote".
//           The days to vote on are picked by the app (Lammah.datePlan), not by the host.

import SwiftUI

struct LammahAvailabilityView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// My picks while editing: day → parts of the day.
    @State private var days: [Date: [DayPart]] = [:]
    @State private var month: Date
    /// true once I tapped "Change my days".
    @State private var isEditing = false
    @State private var editingDay: EditingDay?
    @State private var isSaving = false
    @State private var confirmNone = false
    /// The reminder pop-up (host): who will get it, then Send or Cancel.
    @State private var showReminder = false

    init(lammah: Lammah) {
        self.lammah = lammah
        _month = State(initialValue: lammah.candidateDates.min() ?? BenahTime.today)
    }

    struct EditingDay: Identifiable {
        let day: Date
        var id: Date { day }
    }

    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var hasShared: Bool { myId.map { lammah.hasSharedAvailability($0) } ?? false }
    private var showEditor: Bool { isEditing || !hasShared }
    private var offered: Set<Date> { Set(lammah.candidateDates.map(BenahTime.startOfDay)) }
    private var myAvailability: [DayTimes] { myId.flatMap { lammah.availability[$0] } ?? [] }
    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                if showEditor { editor } else { waiting }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(lammah.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(item: $editingDay) { editing in
            DayTimesSheet(day: editing.day,
                          initial: days[editing.day] ?? [],
                          allowed: lammah.offeredParts(on: editing.day),
                          onSave: { parts in setParts(parts, for: editing.day) },
                          onRemove: { days[editing.day] = nil })
        }
        .alert("None of these days work?", isPresented: $confirmNone) {
            Button("Tell the group") { Task { await save([]) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The group won't wait for your vote. You can change your mind until the host opens the vote.")
        }
        .sheet(isPresented: $showReminder) {
            LammahReminderSheet(people: lammah.waitingForAvailabilityIncludingInvited) { await sendReminder() }
        }
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    // MARK: - Editing my days

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("When are you free?",
                    "Tap the days you can make it. Each day starts as all day; tap the pencil below to pick only the parts of the day that suit you.")
            LammahCalendar(month: $month,
                           isEnabled: { offered.contains(BenahTime.startOfDay($0)) },
                           isSelected: { days[$0] != nil },
                           detail: { days[$0]?.shortLabel },
                           onTap: { day in toggle(day) },
                           selectedLegend: "Your availability",
                           availableLegend: "Offered days")
            if !days.isEmpty {
                Text("Check your times")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                DayTimesList(items: sortedDays, canEdit: { canChooseTimes(on: $0.day) }) {
                    editingDay = EditingDay(day: $0.day)
                }
            }
        }
    }

    private var sortedDays: [DayTimes] {
        days.map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    /// A day offered at a single time has nothing to choose, so it gets no edit button.
    private func canChooseTimes(on day: Date) -> Bool { lammah.offeredParts(on: day).count > 1 }

    private func toggle(_ day: Date) {
        if days[day] != nil {
            days[day] = nil
        } else {
            days[day] = lammah.offeredParts(on: day)
        }
    }

    /// Only the times the host offered count, so anything else is dropped.
    private func setParts(_ parts: [DayPart], for day: Date) {
        let allowed = Set(lammah.offeredParts(on: day))
        let kept = parts.filter { allowed.contains($0) }
        days[day] = kept.isEmpty ? nil : kept
    }

    private func startEditing() {
        days = Dictionary(uniqueKeysWithValues: myAvailability.map { ($0.day, $0.parts) })
        if let first = days.keys.min() { month = first }
        isEditing = true
    }

    // MARK: - After saving

    private var waiting: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            if myAvailability.isEmpty {
                heading("You can't make any of these days",
                        "The group knows, and won't wait for your vote. You can change your mind until the host opens the vote.")
            } else {
                heading("Your days are in",
                        isHost ? "Start the vote when you're ready. You can change your days until then."
                               : "You can change your days until the vote opens.")
            }

            // Who has shared is for the host only. Members see just their own days.
            if isHost { progressCard }

            if !myAvailability.isEmpty {
                // The days I picked: shown as they are, changed with the button below.
                DayTimesList(items: myAvailability, canEdit: { _ in false }) { _ in }
            }
            Button("Change my days") { startEditing() }
                .buttonStyle(.benah(.secondary))
                .disabled(isSaving)
        }
    }

    /// "1 of 3 shared their days": out of everyone in the Lammah, invited people included.
    private var progressCard: some View {
        let done = lammah.answeredAvailabilityCount
        let total = lammah.everyoneCount
        let waitingPeople = lammah.waitingForAvailabilityIncludingInvited
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(done) of \(total) shared their days")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
            if !waitingPeople.isEmpty {
                Text("Waiting for \(names.list(waitingPeople, firstNamesOnly: true))")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(lammah.participantIds.enumerated()), id: \.element) { index, id in
                    memberRow(id)
                        .overlay(alignment: .bottom) { if index < lammah.participantIds.count - 1 { Divider() } }
                }
            }
            if isHost && !waitingPeople.isEmpty {
                Button("Send a reminder") { showReminder = true }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isSaving)
            }
        }
        .benahCard()
    }

    private func memberRow(_ id: String) -> some View {
        let isUnavailable = lammah.unavailable.contains(id)
        let isInvited = lammah.invitedIds.contains(id)
        let shared = lammah.hasSharedAvailability(id)
        let badge = isUnavailable ? "Can't make it" : (shared ? "Shared" : (isInvited ? "Invited" : "Waiting"))
        let tone: BadgeTone = isUnavailable ? .neutral : (shared ? .success : (isInvited ? .neutral : .warning))
        return LammahPlanMemberRow(userId: id, myId: myId, badge: badge, tone: tone)
            .padding(.vertical, Space.s8)
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if showEditor {
            BottomActionBar {
                Button {
                    Task { await save(sortedDays) }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Save my days") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(days.isEmpty || isSaving)
                // The host organises it, so "none of these days work" is for members only.
                if !isHost {
                    Button("None of these days work") { confirmNone = true }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isSaving)
                }
                if hasShared {
                    Button("Cancel") { isEditing = false }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isSaving)
                }
            }
        } else if isHost {
            // The days to vote on are picked by the app (see Lammah.datePlan).
            BottomActionBar {
                Button {
                    Task { await startVote() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Start the vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(lammah.suggestedVoteDays.isEmpty || isSaving)
            }
        }
    }

    // MARK: - Saving

    private func save(_ list: [DayTimes]) async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).saveAvailability(lammah.id, days: list)
            isEditing = false
            toasts.show(list.isEmpty ? "The group knows none of the days work for you."
                                     : "Your days are saved.",
                        tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func startVote() async {
        guard let me = session.currentUser else { return }
        let picked = Array(lammah.suggestedVoteDays.prefix(10))
        guard !picked.isEmpty else { return }
        // The vote shows the times everyone shares, or the offered times when there are none.
        let times: [DayTimes] = picked.map { lammah.voteTimes(on: $0) }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).startDateVote(lammah.id, options: picked, times: times)
            toasts.show("The vote is open. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Sends the reminder after the host taps Send in the pop-up. Returns true when it went out.
    private func sendReminder() async -> Bool {
        guard let me = session.currentUser else { return false }
        do {
            let count = try await LammahService(store: session.store, me: me).remindAvailability(lammah.id)
            toasts.show("Reminder sent to \(count) \(count == 1 ? "person" : "people").",
                        tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }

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
}

// MARK: - Reminder pop-up

/// "Send a reminder?": lists who will get it, with Send and Cancel.
struct LammahReminderSheet: View {
    let people: [String]
    /// Sends the reminder. Returns true when it went out (then the sheet closes).
    let onSend: () async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var isSending = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Send a reminder?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("These \(people.count == 1 ? "person hasn't" : "\(people.count) people haven't") shared their days yet. They'll get a notification.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(people.enumerated()), id: \.element) { index, id in
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: MemberNames.shared.name(id).initials)
                            Text(MemberNames.shared.name(id))
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, Space.s8)
                        .overlay(alignment: .bottom) { if index < people.count - 1 { Divider() } }
                    }
                }
                .padding(.horizontal, Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }
            HStack(spacing: Space.s12) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isSending)
                Button {
                    Task {
                        isSending = true
                        let sent = await onSend()
                        isSending = false
                        if sent { dismiss() }
                    }
                } label: {
                    if isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Send") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSending || people.isEmpty)
            }
        }
        .padding(Space.s20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Small pieces shared with the date vote screens

/// A person with a badge on the right: "Huda Kamal (You)   • Shared".
struct LammahPlanMemberRow: View {
    let userId: String
    let myId: String?
    let badge: String
    var tone: BadgeTone = .neutral

    var body: some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: MemberNames.shared.name(userId).initials)
            Text(MemberNames.shared.display(userId, me: myId))
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Spacer(minLength: Space.s8)
            StatusBadge(badge, tone: tone)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A short coloured message box (Figma "Banner · info" and "Banner · warning").
struct LammahPlanBanner: View {
    enum Tone { case info, warning, success }

    let title: String
    var message: String? = nil
    var tone: Tone = .info

    private var background: Color {
        switch tone {
        case .info: Color.benah.infoTint
        case .warning: Color.benah.warningTint
        case .success: Color.benah.successTint
        }
    }

    private var foreground: Color {
        switch tone {
        case .info: Color.benah.info
        case .warning: Color.benah.warning
        case .success: Color.benah.success
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(tone == .success ? .check : (tone == .warning ? .alert : .info), size: 18)
                .foregroundStyle(foreground)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                if let message {
                    Text(message).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
