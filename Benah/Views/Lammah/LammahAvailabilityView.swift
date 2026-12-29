// LammahAvailabilityView.swift
// Figma: AvailabilityCalendar, ReviewAvailability, PlaceFirst-MemberAvailability,
//        LammahHome-DateResultsReady, LammahHome-WaitingForOthers (all _GhufranShehab_202406259)
// Task: L3 · Share my free days (people first), and the host choosing the days to vote on
//
// Shown inside LammahDetailView while the Lammah is collecting availability.
//   Member: tap the days I can make on the calendar (only the days the host offered), change the
//           parts of a day with the pencil, then "Save my days" (or "Select all days", or tick
//           "None of these days work for me" or "Not sure yet"). After saving I stay on the page,
//           which shows my days and "Change my picks".
//   Host:   the same, and the host also sees who has shared, "Send a reminder", "Edit free days"
//           (adds more days), "My free days". When the days don't settle it by themselves the
//           host is asked: vote, choose on the calendar, move on or add days (Lammah.datePlan).

import SwiftUI

struct LammahAvailabilityView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// My picks while editing: day → parts of the day.
    @State private var days: [Date: [DayPart]] = [:]
    @State private var month: Date
    /// true once I tapped "Change my picks".
    @State private var isEditing = false
    @State private var editingDay: EditingDay?
    @State private var isSaving = false
    /// The reminder pop-up (host): who will get it, then Send or Cancel.
    @State private var showReminder = false
    /// The host's "add free days" page.
    @State private var showAddDates = false
    /// The person the host swiped to remove, while the confirmation is showing.
    @State private var personToRemove: String?
    /// The host's pop-up: go on without some people, or change the dates.
    @State private var showDecision = false
    /// The host is choosing between the tied days on the calendar.
    @State private var isChoosing = false
    /// The tied day the host tapped on the calendar.
    @State private var drawPick: Date?
    /// The host is picking the time in the pop-up.
    @State private var isPickingTime = false
    @State private var timePick: DayPart?
    /// The host's "Invite more people" sheet.
    @State private var showInvite = false
    /// "None of these days work for me" is ticked.
    @State private var noneWork = false
    /// "Not sure yet, I won't vote" is ticked.
    @State private var notSure = false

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
    private var iSkipped: Bool { myId.map { lammah.skipped.contains($0) } ?? false }
    private var answeredWithoutDays: Bool { noneWork || notSure }
    private var isChoosingDay: Bool { isChoosing && !lammah.availabilityDrawDays.isEmpty }
    /// The host added days after I answered, and I haven't looked again.
    private var hasNewDays: Bool {
        myId.map { (lammah.staleAvailabilityIds ?? []).contains($0) && lammah.addedDays != nil } ?? false
    }
    private var offered: Set<Date> { Set(lammah.candidateDates.map(BenahTime.startOfDay)) }
    private var myAvailability: [DayTimes] { myId.flatMap { lammah.availability[$0] } ?? [] }
    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                if showEditor { editor } else if isChoosingDay { chooser } else { waiting }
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
        .fullScreenCover(isPresented: $showAddDates) {
            LammahAddDatesView(lammah: lammah)
        }
        .lammahPopup(isPresented: $showDecision) {
            if !lammah.availabilityDrawDays.isEmpty { drawPopup }
            else if let day = lammah.timeClashDay { timeClashPopup(day) }
            else { decisionPopup }
        }
        .task(id: needsDecision) {
            isChoosing = false
            isPickingTime = false
            showDecision = needsDecision
        }
        // Days added: start again from what I had picked, on the first new day's month.
        .onChange(of: hasNewDays) { _, isNew in
            if isNew { prefill() }
        }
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
            if !hasShared && days.isEmpty { prefill() }
        }
    }

    private func prefill() {
        guard !myAvailability.isEmpty else { return }
        days = Dictionary(uniqueKeysWithValues: myAvailability.map { ($0.day, $0.parts) })
        noneWork = false
        notSure = false
        if let first = lammah.addedDays?.filter({ offered.contains($0) }).min() { month = first }
    }

    // MARK: - Editing my days

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            heading("When are you free?")
            if hasNewDays {
                LammahPlanBanner(title: "The host added more free dates",
                                 message: "Add any new days you're free: \((lammah.addedDays ?? []).filter { offered.contains($0) }.map(\.lammahShortDay).joined(separator: ", ")).")
            }
            LammahChosenPlaceCard(lammah: lammah)
            LammahSelectAllRow { selectAll() }
                .disabled(isSaving)
            LammahCalendar(style: .compact,
                           month: $month,
                           isEnabled: { offered.contains(BenahTime.startOfDay($0)) },
                           isSelected: { !answeredWithoutDays && days[$0] != nil },
                           onTap: { day in toggle(day) },
                           selectedLegend: "Your availability",
                           availableLegend: lammah.approach == .placeFirst ? "Place is free" : "Proposed days",
                           pickCount: { pickCount(on: $0) })
            LammahAnswerOptions(noneWork: $noneWork, notSure: $notSure)
                .disabled(isSaving)
            if !answeredWithoutDays && !days.isEmpty {
                Text("Your times")
                    .benahFont(.bodyMStrong)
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
        return others + (!answeredWithoutDays && days[day] != nil ? 1 : 0)
    }

    private var sortedDays: [DayTimes] {
        days.filter { offered.contains($0.key) }
            .map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    /// A day offered at a single time has nothing to choose, so it gets no edit button.
    private func canChooseTimes(on day: Date) -> Bool { lammah.offeredParts(on: day).count > 1 }

    private func toggle(_ day: Date) {
        // Tapping a day unticks the boxes and starts from that day.
        if answeredWithoutDays { noneWork = false; notSure = false; days = [:] }
        if days[day] != nil {
            days[day] = nil
        } else {
            days[day] = lammah.offeredParts(on: day)
        }
    }

    private func selectAll() {
        noneWork = false
        notSure = false
        for day in offered where day >= BenahTime.today {
            days[day] = days[day] ?? lammah.offeredParts(on: day)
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
        notSure = iSkipped
        isEditing = true
    }

    // MARK: - After saving

    private var waiting: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            waitingHeader
            if iAmUnavailable {
                LammahPlanBanner(title: "None of these days work for you",
                                 message: "Changed your mind? Tap \"Change my picks\".", tone: .warning)
            } else if iSkipped {
                LammahPlanBanner(title: "You're not voting yet",
                                 message: "Nobody is waiting for you. Tap \"Change my picks\" to pick days.")
            }
            LammahChosenPlaceCard(lammah: lammah)
            // Who has answered is for the host only.
            if isHost { progressCard }
            daysCard
        }
    }

    private var waitingHeader: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 2) {
                heading(isHost && !lammah.waitingForAvailabilityIncludingInvited.isEmpty
                        ? "Waiting for replies" : "Your answer is in", isSection: true)
                Text(isHost ? "You'll be told if there's something to decide."
                            : "You'll be told when the date is set.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            // Adds more days for everyone: a small control, not a page-wide button.
            if isHost {
                Button { showAddDates = true } label: {
                    HStack(spacing: 6) {
                        BenahIconView(.calendar, size: 14)
                        Text("Edit free days").benahFont(.labelM).lineLimit(1)
                    }
                    .foregroundStyle(Color.benah.brandNavy)
                    .padding(.horizontal, Space.s12)
                    .frame(height: 36)
                    .background(Color.benah.brandNavyTint, in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .accessibilityLabel("Edit free days")
            }
        }
    }

    /// Every offered day with how many picked it, and a tick on the ones I picked.
    private var daysCard: some View {
        let total = max(lammah.memberCount, 1)
        let mine = Dictionary(uniqueKeysWithValues: myAvailability.map { (BenahTime.startOfDay($0.day), $0.parts) })
        let list = lammah.candidateDates.map(BenahTime.startOfDay).sorted()
        return VStack(alignment: .leading, spacing: Space.s4) {
            HStack {
                Text("Days")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s8)
                Button { startEditing() } label: {
                    Text("Change my picks")
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
            ForEach(Array(list.enumerated()), id: \.element) { index, day in
                dayRow(day, parts: mine[day], total: total)
                    .overlay(alignment: .bottom) { if index < list.count - 1 { Divider() } }
            }
        }
        .benahCard()
    }

    private func dayRow(_ day: Date, parts: [DayPart]?, total: Int) -> some View {
        let count = lammah.availableMembers(on: day).count
        return HStack(spacing: Space.s12) {
            ZStack {
                if parts != nil {
                    Circle().fill(Color.benah.lammahSolid)
                    BenahIconView(.check, size: 12).foregroundStyle(Color.benah.textOnBrand)
                } else {
                    Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1.5)
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(day.lammahShortDay)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if let parts, parts.isTimeSet {
                    Text(parts.summary)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: Space.s8)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(count) of \(total)")
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textSecondary)
                ProgressView(value: Double(min(count, total)), total: Double(total))
                    .tint(Color.benah.lammahSolid)
                    .frame(width: 56)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Space.s8)
        .accessibilityElement(children: .combine)
        .accessibilityValue(parts != nil ? "You picked this day" : "")
    }

    private var saveTitle: String {
        if answeredWithoutDays { return "Send my answer" }
        let count = sortedDays.count
        return count == 0 ? "Save my days" : "Save \(count) \(count == 1 ? "day" : "days")"
    }

    private var needsDecision: Bool { isHost && !showEditor && lammah.needsHostDayDecision }

    /// One day (or none) is left and going on would leave someone out: move on, or add days.
    @ViewBuilder
    private var decisionPopup: some View {
        let days = lammah.suggestedVoteDays
        let out = lammah.unavailable
        let outNames = names.list(out, firstNamesOnly: true)
        let dayNames = days.map(\.lammahShortDay).joined(separator: ", ")
        LammahPopupHeader(
            title: days.isEmpty ? "No date works"
                : (out.isEmpty ? "No date suits everyone" : "\(outNames) can't make any date"),
            message: days.isEmpty ? "Nobody is free on these dates. Add more free days."
                : "Move on with \(dayNames), or add more free days.")
        if !days.isEmpty {
            Button {
                Task { await continueWithoutMissing() }
            } label: {
                if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                else { Text("Move on with \(dayNames)") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isSaving)
        }
        editDaysButton(isMain: days.isEmpty)
    }

    private func editDaysButton(isMain: Bool = false) -> some View {
        Button("Edit free days") {
            showDecision = false
            showAddDates = true
        }
        .buttonStyle(.benah(isMain ? .primary : .secondary))
        .disabled(isSaving)
    }

    /// Two or more days were picked by the same number of people: vote, or choose on the calendar.
    @ViewBuilder
    private var drawPopup: some View {
        let tied = lammah.availabilityDrawDays
        let everyone = lammah.everyoneIsFree(onAll: tied)
        LammahPopupHeader(
            title: "It's a draw",
            message: "\(tied.map(\.lammahShortDay).joined(separator: " and ")) were picked by the same number of people"
                + (everyone ? ", and they suit everyone." : ". They don't suit everyone."))
        Button("Open a vote") { Task { await continueWithoutMissing() } }
            .buttonStyle(.benah(.primary))
            .disabled(isSaving)
        Button("Choose") {
            showDecision = false
            drawPick = nil
            if let first = tied.first { month = first }
            isChoosing = true
        }
        .buttonStyle(.benah(.secondary))
        .disabled(isSaving)
        if !everyone { editDaysButton() }
    }

    /// Everyone is free on the day, but their times don't overlap: vote on the time, or choose it.
    @ViewBuilder
    private func timeClashPopup(_ day: Date) -> some View {
        LammahPopupHeader(title: "The times don't match",
                          message: "Everyone is free on \(day.lammahShortDay), but not at the same time.")
        if isPickingTime {
            ForEach(lammah.timeOptions, id: \.self) { part in
                Button { timePick = part } label: {
                    HStack(spacing: Space.s12) {
                        Text(part.name)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Spacer(minLength: Space.s8)
                        RadioView(isSelected: timePick == part)
                    }
                    .padding(Space.s12)
                    .background(timePick == part ? Color.benah.lammahTint : Color.benah.bgSunken,
                                in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(timePick == part ? .isSelected : [])
            }
            Button("Submit") { Task { await chooseTime() } }
                .buttonStyle(.benah(.primary))
                .disabled(timePick == nil || isSaving)
            Button("Back") { isPickingTime = false }
                .buttonStyle(.benah(.tertiary))
                .disabled(isSaving)
        } else {
            Button("Open a vote") { Task { await startTimeVote() } }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
            Button("Choose") {
                timePick = nil
                isPickingTime = true
            }
            .buttonStyle(.benah(.secondary))
            .disabled(isSaving)
        }
    }

    /// "Choose": only the tied days can be tapped, none picked to begin with.
    private var chooser: some View {
        let tied = lammah.availabilityDrawDays
        return VStack(alignment: .leading, spacing: Space.s16) {
            heading("Choose the date")
            Text("Tap one of the grey days, then submit.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            LammahCalendar(month: $month,
                           isEnabled: { tied.contains(BenahTime.startOfDay($0)) },
                           isSelected: { drawPick == BenahTime.startOfDay($0) },
                           onTap: { drawPick = BenahTime.startOfDay($0) },
                           selectedLegend: "Your choice",
                           availableLegend: "Can be chosen",
                           pickCount: { lammah.availableMembers(on: $0).count })
        }
    }

    private func startTimeVote() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).startTimeVote(lammah.id)
            showDecision = false
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func chooseTime() async {
        guard let me = session.currentUser, let part = timePick else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).chooseTime(lammah.id, part: part)
            showDecision = false
            toasts.show("Date selected. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func goAheadWithoutInvited() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).goAheadWithoutInvited(lammah.id)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func chooseDrawDay() async {
        guard let me = session.currentUser, let day = drawPick else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).chooseDrawDay(lammah.id, day: day)
            isChoosing = false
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
                Text("\(done) of \(total) answered")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: 0)
                if lammah.participantIds.count <= LammahRules.maxInvites {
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
            if !waitingPeople.isEmpty {
                Button("Send a reminder") { showReminder = true }
                    .buttonStyle(.benah(.secondary, size: .small))
                    .disabled(isSaving)
            }
            if !lammah.awaitedInvitedIds.isEmpty && lammah.waitingForAvailability.isEmpty {
                Button("Decide without those who haven't joined") { Task { await goAheadWithoutInvited() } }
                    .buttonStyle(.benah(.tertiary, size: .small))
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
        let isSkipping = lammah.skipped.contains(id) && lammah.hasSharedAvailability(id)
        let isInvited = lammah.invitedIds.contains(id)
        let shared = lammah.hasSharedAvailability(id)
        let badge = isUnavailable ? "Can't make it"
            : (isSkipping ? "Not voting" : (shared ? "Shared" : (isInvited ? "Invited" : "Waiting")))
        let tone: BadgeTone = isUnavailable || isSkipping ? .neutral
            : (shared ? .success : (isInvited ? .neutral : .warning))
        return LammahPlanMemberRow(userId: id, myId: myId, badge: badge, tone: tone)
            .padding(.vertical, Space.s8)
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if showEditor {
            BottomActionBar {
                Button {
                    Task { await save(answeredWithoutDays ? [] : sortedDays, skip: notSure) }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(saveTitle) }
                }
                .buttonStyle(.benah(.primary))
                .disabled((days.isEmpty && !answeredWithoutDays) || isSaving)
                if hasShared {
                    Button("Cancel") { isEditing = false }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isSaving)
                }
            }
        } else if isChoosingDay {
            BottomActionBar {
                Button {
                    Task { await chooseDrawDay() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Submit") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(drawPick == nil || isSaving)
                Button("Back") {
                    isChoosing = false
                    showDecision = true
                }
                .buttonStyle(.benah(.tertiary))
                .disabled(isSaving)
            }
        } else if needsDecision {
            BottomActionBar {
                Button("Choose") { showDecision = true }
                    .buttonStyle(.benah(.primary))
            }
        } else if isHost && lammah.canSelectAgreedDate {
            // Normally the app selects it by itself; this is there if that didn't go through.
            BottomActionBar {
                Button {
                    Task { await selectAgreedDate() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text("Select the agreed date") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
            }
        }
    }

    // MARK: - Saving

    private func save(_ list: [DayTimes], skip: Bool) async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).saveAvailability(lammah.id, days: list, skip: skip)
            isEditing = false
            toasts.show(skip ? "Got it. Nobody will wait for your vote."
                            : (list.isEmpty ? "Got it. None of these days work for you." : "Your days are saved."),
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
