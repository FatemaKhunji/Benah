// LammahAvailabilityView.swift
// Figma: AvailabilityCalendar, ReviewAvailability, PlaceFirst-MemberAvailability,
//        LammahHome-DateResultsReady, LammahHome-WaitingForOthers (all _GhufranShehab_202406259)
// Task: L3 · Share my free days (people first), and the host choosing the days to vote on
//
// Shown inside LammahDetailView while the Lammah is collecting availability.
//   Member: tap the days I can make on the calendar (only the days the host offered), change the
//           parts of a day with the pencil, then "Save my days" (or tick "None of these days
//           work for me" and send that). After saving I stay on the page,
//           which shows my days and "Change my days".
//   Host:   the same, and the host also sees who has shared, "Send a reminder",
//           "My free days". A vote only follows a tie, and the host opens it
//           (see Lammah.datePlan).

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
    /// The reminder pop-up (host): who will get it, then Send or Cancel.
    @State private var showReminder = false
    /// The host's "change the dates" page.
    @State private var showEditDates = false
    /// The person the host swiped to remove, while the confirmation is showing.
    @State private var personToRemove: String?
    /// The host's pop-up: go on without some people, or change the dates.
    @State private var showDecision = false
    /// The tied day the host tapped in the draw pop-up.
    @State private var drawPick: Date?
    /// The host asked for new dates, so the date page opens with nothing picked.
    @State private var chooseNewDates = false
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
        .fullScreenCover(isPresented: $showEditDates) {
            LammahEditDatesView(lammah: lammah, startsEmpty: chooseNewDates)
        }
        .lammahPopup(isPresented: $showDecision) {
            if let person = lammah.loneOutlier { outlierPopup(person) }
            else if !lammah.availabilityDrawDays.isEmpty { drawPopup }
            else if case .timeClash(let day) = lammah.datePlan { timeClashPopup(day) }
            else { decisionPopup }
        }
        .task(id: needsDecision) { showDecision = needsDecision }
        // Everyone agrees on one day: it is selected without asking the host.
        .task(id: lammah.canSelectAgreedDate) {
            if isHost && lammah.canSelectAgreedDate { await selectAgreedDate() }
        }
        .alert("Remove \(personToRemove.map { names.firstName($0) } ?? "member")?",
               isPresented: Binding(get: { personToRemove != nil }, set: { if !$0 { personToRemove = nil } }),
               presenting: personToRemove) { id in
            Button("Remove", role: .destructive) { Task { await remove(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("They leave this Lammah and their answer is deleted.")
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
            LammahChosenPlaceCard(lammah: lammah)
            LammahCalendar(month: $month,
                           isEnabled: { offered.contains(BenahTime.startOfDay($0)) },
                           isSelected: { !noneWork && days[$0] != nil },
                           onTap: { day in toggle(day) },
                           selectedLegend: "Your availability",
                           availableLegend: lammah.approach == .placeFirst ? "Place is free" : "Offered days",
                           pickCount: { pickCount(on: $0) })
            Text("The small number is how many people picked that day.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            LammahNoneWorkBox(isOn: $noneWork)
                .disabled(isSaving)
            if !noneWork && !days.isEmpty {
                Text("Your days")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                DayTimesList(items: sortedDays, canEdit: { canChooseTimes(on: $0.day) }) {
                    editingDay = EditingDay(day: $0.day)
                }
            }
        }
    }

    /// Everyone else's saved picks, plus mine as it is on screen.
    private func pickCount(on day: Date) -> Int {
        let day = BenahTime.startOfDay(day)
        let others = lammah.availableMembers(on: day).filter { $0 != myId }.count
        return others + (!noneWork && days[day] != nil ? 1 : 0)
    }

    private var pickCounts: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            heading("How many picked each day", isSection: true)
            ForEach(lammah.candidateDates.sorted(), id: \.self) { day in
                let count = lammah.availableMembers(on: day).count
                HStack {
                    Text(day.lammahShortDay)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer(minLength: Space.s8)
                    Text("\(count) \(count == 1 ? "person" : "people")")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .benahCard()
    }

    private var sortedDays: [DayTimes] {
        days.filter { offered.contains($0.key) }
            .map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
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
            }
            LammahChosenPlaceCard(lammah: lammah)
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
            pickCounts
        }
    }

    private var needsDecision: Bool { isHost && !showEditor && lammah.needsHostDayDecision }

    /// Everyone answered and going on would leave someone out, or nothing works at all.
    @ViewBuilder
    private var decisionPopup: some View {
        let days = lammah.suggestedVoteDays
        let out = lammah.unavailable
        let outNames = names.list(out, firstNamesOnly: true)
        let dayNames = days.map(\.lammahShortDay).joined(separator: ", ")
        LammahPopupHeader(
            title: out.isEmpty ? "No date suits everyone" : "\(outNames) can't make any date",
            message: days.isEmpty ? "Nobody is free on these dates. Change them to start a vote."
                : "Continue with \(dayNames), or change the dates.")
        if !days.isEmpty {
            Button {
                Task { await continueWithoutMissing() }
            } label: {
                if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                else { Text(out.isEmpty ? "Continue" : "Continue without \(out.count == 1 ? outNames : "them")") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isSaving)
        }
        Button("Change the dates") {
            showDecision = false
            chooseNewDates = false
            showEditDates = true
        }
        .buttonStyle(.benah(days.isEmpty ? .primary : .secondary))
        .disabled(isSaving)
    }

    /// Two or more days were picked by the same number of people.
    @ViewBuilder
    private var drawPopup: some View {
        let tied = lammah.availabilityDrawDays
        LammahPopupHeader(title: "It's a draw",
                          message: "These days were picked by the same number of people.")
        ForEach(tied, id: \.self) { day in
            let count = lammah.availableMembers(on: day).count
            Button { drawPick = day } label: {
                HStack(spacing: Space.s12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.lammahShortDay)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text("Picked by \(count)")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: Space.s8)
                    RadioView(isSelected: drawPick == day)
                }
                .padding(Space.s12)
                .background(drawPick == day ? Color.benah.lammahTint : Color.benah.bgSunken,
                            in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(drawPick == day ? .isSelected : [])
        }
        Button("Go with this day") { Task { await chooseDrawDay() } }
            .buttonStyle(.benah(.primary))
            .disabled(drawPick.map { !tied.contains($0) } ?? true || isSaving)
        Button("Open a vote with these days") { Task { await continueWithoutMissing() } }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
        if !lammah.everyoneIsFree(onAll: tied) {
            Button("Edit free dates") {
                showDecision = false
                chooseNewDates = false
                showEditDates = true
            }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
        }
    }

    /// Everyone else agrees; one person picked none of their days.
    @ViewBuilder
    private func outlierPopup(_ person: String) -> some View {
        let name = names.firstName(person)
        LammahPopupHeader(title: "\(name) picked different days",
                          message: "Everyone else is free on the same days. Go on without \(name), or change the days.")
        Button {
            Task { await goOnWithout() }
        } label: {
            if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Go on without \(name)") }
        }
        .buttonStyle(.benah(.primary))
        .disabled(isSaving)
        Button("Change the days") { openDates(new: false) }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
    }

    private func goOnWithout() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).goOnWithout(lammah.id)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Everyone is free on the day, but their times don't overlap.
    @ViewBuilder
    private func timeClashPopup(_ day: Date) -> some View {
        LammahPopupHeader(title: "The times don't match",
                          message: "Everyone is free on \(day.lammahShortDay), but not at the same time.")
        if !lammah.unavailable.isEmpty {
            Text("\(names.list(lammah.unavailable, firstNamesOnly: true)) can't make any date.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.warning)
        }
        Button("Select this day") { Task { await continueWithoutMissing() } }
            .buttonStyle(.benah(.primary))
            .disabled(isSaving)
        Button("Edit the date and times") { openDates(new: false) }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
        Button("Choose new dates") { openDates(new: true) }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
    }

    private func openDates(new: Bool) {
        showDecision = false
        chooseNewDates = new
        showEditDates = true
    }

    private func chooseDrawDay() async {
        guard let me = session.currentUser, let day = drawPick else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).chooseDrawDay(lammah.id, day: day)
            showDecision = false
            toasts.show("Date selected. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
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
                    SwipeActionsRow(actions: removeActions(for: id), style: .square) { memberRow(id) }
                        .overlay(alignment: .bottom) { if index < lammah.participantIds.count - 1 { Divider() } }
                }
            }
            if isHost && lammah.participantIds.count > 1 {
                Text("Swipe left on someone to remove them.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if isHost && !waitingPeople.isEmpty {
                Button("Send a reminder") { showReminder = true }
                    .buttonStyle(.benah(.secondary))
                    .disabled(isSaving)
            }
        }
        .benahCard()
    }

    /// Everyone but the host can be removed.
    private func removeActions(for id: String) -> [SwipeAction] {
        guard isHost, id != lammah.hostId else { return [] }
        return [SwipeAction(title: "Remove", icon: .trash, tint: Color.benah.danger) { personToRemove = id }]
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
        } else if needsDecision {
            BottomActionBar {
                Button("Choose what to do") { showDecision = true }
                    .buttonStyle(.benah(.primary))
            }
        } else if isHost {
            // The days to vote on are picked by the app (see Lammah.datePlan).
            BottomActionBar {
                let waitingCount = lammah.waitingForAvailabilityIncludingInvited.count
                Button {
                    Task {
                        await selectAgreedDate()
                    }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(lammah.canSelectAgreedDate ? "Select the agreed date" : "Waiting for everyone") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(waitingCount > 0 || !lammah.canSelectAgreedDate || isSaving)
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
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func continueWithoutMissing() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).continueWithoutMissing(lammah.id)
            showDecision = false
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

    private func remove(_ userId: String) async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).removeMember(userId, from: lammah.id)
            toasts.show("\(names.firstName(userId)) was removed.", tone: .info, reduceMotion: reduceMotion)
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
