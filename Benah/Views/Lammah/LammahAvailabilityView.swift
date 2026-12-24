// LammahAvailabilityView.swift
// Figma: AvailabilityCalendar, ReviewAvailability, PlaceFirst-MemberAvailability,
//        LammahHome-DateResultsReady, LammahHome-WaitingForOthers (all _GhufranShehab_202406259)
// Task: L3 · Share my free days (people first), and the host choosing the days to vote on
//
// Shown inside LammahDetailView while the Lammah is collecting availability.
//   Member: tap the days I can make on the calendar (only the days the host offered), change the
//           parts of a day with the pencil, then "Save my days" (or tick "None of these days
//           work for me" and send that). Saving takes me back to the list;
//           opening the Lammah again shows my days and "Change my days".
//   Host:   the same, but after saving the host stays here: who has shared, "Send a reminder",
//           "My free days", and "Start the vote". The days to vote on are picked by the app
//           (Lammah.datePlan), not by the host.

import SwiftUI

struct LammahAvailabilityView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    /// My picks while editing: day → parts of the day.
    @State private var days: [Date: [DayPart]] = [:]
    @State private var month: Date
    /// true once I tapped "Change my days".
    @State private var isEditing = false
    @State private var editingDay: EditingDay?
    @State private var isSaving = false
    /// The reminder pop-up (host): who will get it, then Send or Cancel.
    @State private var showReminder = false
    /// The host's "add more days" sheet.
    @State private var showAddDays = false
    /// The host's "Invite more people" sheet.
    @State private var showInvite = false
    /// "None of these days work for me" is ticked.
    @State private var noneWork = false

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
    private var iAmUnavailable: Bool { myId.map { lammah.unavailable.contains($0) } ?? false }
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
        .sheet(isPresented: $showReminder) {
            LammahReminderSheet(people: lammah.waitingForAvailabilityIncludingInvited) { await sendReminder() }
        }
        .sheet(isPresented: $showAddDays) {
            LammahAddDaysSheet(lammah: lammah)
        }
        .sheet(isPresented: $showInvite) {
            LammahInviteSheet(lammah: lammah)
        }
        .task(id: lammah.participantIds) {
            // Again after an invite, so new people show by name.
            await names.load(lammah.participantIds, from: session.store)
        }
        .task {
            // Asked to look at my days again (the host added days): start from what I picked.
            if !hasShared && days.isEmpty && !myAvailability.isEmpty {
                days = Dictionary(uniqueKeysWithValues: myAvailability.map { ($0.day, $0.parts) })
            }
        }
    }

    // MARK: - Editing my days

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("When are you free?")
            LammahCalendar(month: $month,
                           isEnabled: { offered.contains(BenahTime.startOfDay($0)) },
                           isSelected: { !noneWork && days[$0] != nil },
                           detail: { noneWork ? nil : days[$0]?.shortLabel },
                           onTap: { day in toggle(day) },
                           selectedLegend: "Your availability",
                           availableLegend: "Offered days")
            LammahNoneWorkBox(isOn: $noneWork)
                .disabled(isSaving)
            if !noneWork && !days.isEmpty {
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
        // Tapping a day unticks the box and starts from that day.
        if noneWork { noneWork = false; days = [:] }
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
        noneWork = iAmUnavailable
        isEditing = true
    }

    // MARK: - After saving

    private var waiting: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            // Who has shared is for the host only. Members just see their own days.
            if isHost {
                heading(iAmUnavailable ? "Your answer is in" : "Your days are in")
                progressCard
                if lammah.needsHostDayDecision { noCommonDayCard }
            }
            if iAmUnavailable {
                LammahPlanBanner(title: "None of these days work for you",
                                 message: "Changed your mind? You can still pick days.", tone: .warning)
            } else {
                heading("My free days", isSection: isHost)
                // The days I picked: shown as they are, changed with the button below.
                DayTimesList(items: myAvailability, canEdit: { _ in false }) { _ in }
            }
            Button("Change my days") { startEditing() }
                .buttonStyle(.benah(.secondary))
                .disabled(isSaving)
        }
    }

    /// Everyone answered and no day suits everyone: add more days, or vote on the fewest days
    /// that include every member.
    private var noCommonDayCard: some View {
        let options = lammah.suggestedVoteDays
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("No day suits everyone")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(options.isEmpty
                 ? "Nobody can make any of these days. Add more days."
                 : "Add more days, or vote on \(options.map(\.lammahShortDay).joined(separator: " and ")), which include everyone.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            Button("Add more days") { showAddDays = true }
                .buttonStyle(.benah(.secondary))
                .disabled(isSaving)
            if !options.isEmpty {
                Button {
                    Task { await startVote() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Vote on these days") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
            }
        }
        .benahCard()
    }

    /// "1 of 3 shared their days": out of everyone in the Lammah, invited people included.
    private var progressCard: some View {
        let done = lammah.answeredAvailabilityCount
        let total = lammah.everyoneCount
        let waitingPeople = lammah.waitingForAvailabilityIncludingInvited
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                Text("\(done) of \(total) shared their days")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: 0)
                if isHost && lammah.participantIds.count <= LammahRules.maxInvites {
                    Button { showInvite = true } label: {
                        HStack(spacing: Space.s4) {
                            BenahIconView(.plus, size: 14)
                            Text("Add")
                        }
                    }
                    .buttonStyle(.benah(.secondary, size: .small))
                    .accessibilityLabel("Invite more people")
                }
            }
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .tint(Color.benah.lammahSolid)
                .accessibilityHidden(true)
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
                    Task { await save(noneWork ? [] : sortedDays) }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(noneWork ? "Send my answer" : "Save my days") }
                }
                .buttonStyle(.benah(.primary))
                .disabled((days.isEmpty && !noneWork) || isSaving)
                if hasShared {
                    Button("Cancel") { isEditing = false }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isSaving)
                }
            }
        } else if isHost && !lammah.needsHostDayDecision {
            // The days to vote on are picked by the app (see Lammah.datePlan).
            BottomActionBar {
                Button {
                    Task {
                        if lammah.canSelectAgreedDate { await selectAgreedDate() } else { await startVote() }
                    }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(lammah.canSelectAgreedDate ? "Select the agreed date" : "Start the vote") }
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
            toasts.show(list.isEmpty ? "Got it. None of these days work for you." : "Your days are saved.",
                        tone: .success, reduceMotion: reduceMotion)
            days = Dictionary(uniqueKeysWithValues: list.map { ($0.day, $0.parts) })
            // Members go back to the list; reopening the Lammah shows their days. The host stays
            // here, because the host starts the vote from this page.
            if !isHost { dismiss() }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func selectAgreedDate() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).selectAgreedDate(lammah.id)
            toasts.show("Date selected. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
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

    private func heading(_ text: String, isSection: Bool = false) -> some View {
        Text(text)
            .benahFont(isSection ? .title3 : .title1)
            .foregroundStyle(Color.benah.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Reminder pop-up

/// "Send a reminder?": lists who will get it, with Send and Cancel.
struct LammahReminderSheet: View {
    let people: [String]
    /// What they haven't done yet, e.g. "shared their days" or "voted".
    var action: String = "shared their days"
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
            Text("\(people.count == 1 ? "This person hasn't" : "These \(people.count) people haven't") \(action) yet. They'll get a notification.")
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

// MARK: - Add more days (host)

/// The host adds days nobody has been asked about yet. Everyone is asked to update their days.
struct LammahAddDaysSheet: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// New day → the times offered on it (all day unless changed with the pencil).
    @State private var picked: [Date: [DayPart]] = [:]
    @State private var month: Date = BenahTime.today
    @State private var isSaving = false
    @State private var editingDay: LammahAvailabilityView.EditingDay?

    private var existing: Set<Date> { Set(lammah.candidateDates.map(BenahTime.startOfDay)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text("Add more days")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    LammahCalendar(month: $month,
                                   isEnabled: { $0 >= BenahTime.today && !existing.contains($0) },
                                   isSelected: { picked[$0] != nil },
                                   detail: { picked[$0]?.shortLabel },
                                   onTap: { day in
                                       if picked[day] != nil { picked[day] = nil } else { picked[day] = DayPart.allCases }
                                   })
                    if !picked.isEmpty {
                        Text("\(picked.count) \(picked.count == 1 ? "day" : "days") selected")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        DayTimesList(items: pickedTimes) { editingDay = LammahAvailabilityView.EditingDay(day: $0.day) }
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .benahScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editingDay) { editing in
                DayTimesSheet(day: editing.day,
                              initial: picked[editing.day] ?? [],
                              onSave: { picked[editing.day] = $0 },
                              onRemove: { picked[editing.day] = nil })
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Add days") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(picked.isEmpty || isSaving)
                }
            }
        }
        .toastHost()
    }

    private var pickedTimes: [DayTimes] {
        picked.map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).addCandidateDays(lammah.id, days: pickedTimes)
            toasts.show("Days added. Everyone has been asked to update their days.",
                        tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
