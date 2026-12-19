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
//   Host:   the same, plus a panel to choose which days go to the vote (best days first).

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
    /// The days the host ticked for the vote. nil = the best days (see `bestDays`).
    @State private var chosen: Set<Date>?
    @State private var confirmNone = false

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
        let done = lammah.memberIds.filter { lammah.hasSharedAvailability($0) }.count
        let total = lammah.memberIds.count
        return VStack(alignment: .leading, spacing: Space.s16) {
            if myAvailability.isEmpty {
                heading("You can't make any of these days",
                        "The group knows, and won't wait for your vote. You can change your mind until the host opens the vote.")
            } else {
                heading("Your days are in",
                        "We'll tell you when the vote opens. You can change your days until then.")
                DayTimesList(items: myAvailability, canEdit: { canChooseTimes(on: $0.day) }) { item in
                    startEditing()
                    editingDay = EditingDay(day: item.day)
                }
            }

            VStack(alignment: .leading, spacing: Space.s12) {
                Text("\(done) of \(total) shared their days")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(Color.benah.lammahSolid)
                    .accessibilityHidden(true)
                if !lammah.waitingForAvailability.isEmpty {
                    Text("Waiting for \(names.list(lammah.waitingForAvailability, firstNamesOnly: true))")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                VStack(spacing: 0) {
                    ForEach(Array(lammah.memberIds.enumerated()), id: \.element) { index, id in
                        memberRow(id)
                            .overlay(alignment: .bottom) { if index < lammah.memberIds.count - 1 { Divider() } }
                    }
                }
            }
            .benahCard()

            if isHost { hostPanel }
        }
    }

    private func memberRow(_ id: String) -> some View {
        let isUnavailable = lammah.unavailable.contains(id)
        let shared = lammah.hasSharedAvailability(id)
        return LammahPlanMemberRow(userId: id, myId: myId,
                                   badge: isUnavailable ? "Can't make it" : (shared ? "Shared" : "Waiting"),
                                   tone: isUnavailable ? .neutral : (shared ? .success : .warning))
            .padding(.vertical, Space.s8)
    }

    // MARK: - Host: choose the days to vote on

    private var rows: [(day: Date, free: [String])] {
        lammah.daysByAvailability.filter { !$0.free.isEmpty }
    }

    /// The days the app puts forward (everyone's day, or the days most people are free),
    /// until the host changes it. At most ten can go to a vote.
    private var selection: Set<Date> { chosen ?? Set(lammah.suggestedVoteDays.prefix(10)) }

    private var hostPanel: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Choose the days to vote on")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Ticked days are the best match for everyone. Members vote for one of them.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            if rows.isEmpty {
                Text("Nobody is free on any of the days yet.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .benahCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        dayRow(row.day, free: row.free)
                            .overlay(alignment: .bottom) { if index < rows.count - 1 { Divider() } }
                    }
                }
                .padding(.horizontal, Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }
            if !lammah.waitingForAvailability.isEmpty {
                Text("Some members haven't answered yet. You can start the vote now, or wait for them.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private func dayRow(_ day: Date, free: [String]) -> some View {
        let isOn = selection.contains(day)
        let parts = lammah.sharedParts(on: day)
        return Button {
            var next = selection
            if isOn { next.remove(day) } else { next.insert(day) }
            chosen = next
        } label: {
            HStack(spacing: Space.s12) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isOn ? Color.benah.brandNavy : Color.benah.bgSurface)
                    .overlay {
                        if isOn {
                            BenahIconView(.check, size: 16).foregroundStyle(Color.benah.textOnBrand)
                        } else {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.benah.borderStrong, lineWidth: 1.5)
                        }
                    }
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.lammahShortDay)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("\(free.count) of \(lammah.memberIds.count) free · \(parts.isEmpty ? "No time everyone shares" : parts.summary)")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: Space.s8)
            }
            .padding(.vertical, Space.s12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.lammahLongDay), \(free.count) of \(lammah.memberIds.count) free")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            if showEditor {
                Button {
                    Task { await save(sortedDays) }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Save my days") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(days.isEmpty || isSaving)
                Button("None of these days work") { confirmNone = true }
                    .buttonStyle(.benah(.tertiary))
                    .disabled(isSaving)
                if hasShared {
                    Button("Cancel") { isEditing = false }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(isSaving)
                }
            } else {
                if isHost {
                    Button {
                        Task { await startVote() }
                    } label: {
                        if isSaving {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(selection.isEmpty ? "Choose days to vote on" : "Start the vote · \(selection.count) \(selection.count == 1 ? "day" : "days")")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(selection.isEmpty || isSaving)
                }
                Button("Change my days") { startEditing() }
                    .buttonStyle(.benah(isHost ? .tertiary : .secondary))
                    .disabled(isSaving)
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
        let picked = selection.sorted()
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
