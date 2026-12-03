// AvailabilityViews.swift
// Adding your free days once invited (Invitation-PickYourFreeDays,
// NeighboursDinner-YourFreeTimes, PlaceFirst-MemberAvailability) and the
// waiting screen while others add theirs (Invitation-WaitingForOthers).

import SwiftUI

struct MemberAvailabilityView: View {
    let lammah: Lammah
    /// true when opened from "Edit my days" (goes back after sending).
    let isPushed: Bool

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var picked: [DayKey: [DayPart]]
    @State private var editingDay: EditingDay?

    init(lammah: Lammah, isPushed: Bool) {
        self.lammah = lammah
        self.isPushed = isPushed
        // Filled in `onAppear` with what you sent before (for "Edit my days"),
        // because the signed-in user comes from the environment.
        _picked = State(initialValue: [:])
    }

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var placeFirst: Bool { lammah.approach == .placeFirst }
    private var candidates: Set<DayKey> { Set(lammah.candidateDayKeys) }

    private var months: [Date] {
        lammahMonths(from: lammah.candidateDayKeys.first ?? LammahDay.today,
                     to: lammah.candidateDayKeys.last ?? LammahDay.today)
    }

    private var subtitle: String {
        if placeFirst {
            return "Only the times the place is free can be picked. Tick every one that works for you."
        }
        if isHost {
            return "Now pick your own free times on the new days. Each day counts as the whole day unless you add a time."
        }
        return "\(feed.firstName(lammah.hostId)) picked \(LammahDay.summary(of: lammah.candidateDayKeys)). Tap the days that work for you. Each day counts as the whole day unless you add a time."
    }

    var body: some View {
        LammahScreen(title: lammah.title) {
            LammahHeading(title: placeFirst ? "When can you come?" : "When are you free?", subtitle: subtitle)
            if placeFirst { placeFirstCalendar } else { dateFirstCalendar }
            if placeFirst {
                slotChecklist
            } else if !picked.isEmpty {
                TimesList(slots: pickedSlots) { editingDay = EditingDay(id: $0) }
            }
        } bottom: {
            Button(placeFirst ? "Send my answer" : (isHost ? "Save my days" : "Send my days")) { send() }
                .buttonStyle(.benah(.primary))
                .disabled(picked.isEmpty)
        }
        .onAppear {
            if picked.isEmpty, let mine = lammah.availability[uid] {
                for slot in mine { picked[slot.day] = slot.parts }
            }
        }
        .sheet(item: $editingDay) { item in
            let day = item.id
            TimeRangeSheet(day: day, initialParts: picked[day] ?? [],
                           onSave: { picked[day] = $0 },
                           onRemove: { picked[day] = nil })
        }
    }

    private var pickedSlots: [DaySlot] {
        picked.keys.sorted().map { DaySlot(day: $0, parts: picked[$0] ?? []) }
    }

    private var dateFirstCalendar: some View {
        LammahCalendar(months: months, showsWeekColumn: true, legend: LammahCalendar.LegendItem.pickLegend,
                       style: { day in
                           if picked[day] != nil { return .selected(caption: nil) }
                           return candidates.contains(day) ? .available : .plain
                       },
                       onTap: { day in
                           guard candidates.contains(day) else {
                               toasts.show("Only the days the organiser picked can be marked", tone: .info)
                               return
                           }
                           if picked[day] == nil {
                               picked[day] = [] // the whole day, until you add a time
                           } else {
                               editingDay = EditingDay(id: day)
                           }
                       },
                       onWeek: { days in
                           if days.allSatisfy({ picked[$0] != nil }) {
                               for d in days { picked[d] = nil }
                           } else {
                               for d in days where picked[d] == nil { picked[d] = [] }
                           }
                       })
    }

    private var placeFirstCalendar: some View {
        LammahCalendar(months: months,
                       legend: [.init(swatch: .selected, label: "You can come"),
                                .init(swatch: .available, label: "Place is free")],
                       style: { day in
                           if picked[day] != nil { return .selected(caption: nil) }
                           return candidates.contains(day) ? .available : .plain
                       },
                       onTap: { day in toggleSlot(day) })
    }

    private var slotChecklist: some View {
        CardList(items: lammah.candidateDays) { slot in
            Button { toggleSlot(slot.day) } label: {
                HStack(spacing: Space.s12) {
                    IconTile(icon: .clock)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LammahDay.short(slot.day)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text(LammahTime.describe(slot, allDayHours: true)).benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer()
                    CheckboxView(isChecked: .constant(picked[slot.day] != nil)).allowsHitTesting(false)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func toggleSlot(_ day: DayKey) {
        guard let slot = lammah.candidateSlot(day) else {
            toasts.show("Only the times the place is free can be picked", tone: .info)
            return
        }
        if picked[day] != nil { picked[day] = nil } else { picked[day] = slot.parts }
    }

    private func send() {
        var copy = lammah
        copy.availability[uid] = pickedSlots
        Task { await feed.save(copy) }
        toasts.show(placeFirst ? "Answer sent" : "Your days were sent")
        if isPushed { navigator.pop() }
    }
}

// MARK: - Waiting for others

struct WaitingForOthersView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var added: [String] { lammah.respondedIds }
    private var waiting: [String] { lammah.joinedIds.filter { lammah.availability[$0] == nil } }

    /// Host first, then people who added, then the rest.
    private var people: [String] {
        let rest = lammah.activeIds.filter { $0 != lammah.hostId }
        return [lammah.hostId] + rest
    }

    private var myDaysText: String {
        let slots = (lammah.availability[uid] ?? []).sorted { $0.day < $1.day }
        return slots.map { slot -> String in
            let base = "\(LammahDay.weekday(slot.day)) \(LammahDay.dayNumber(slot.day))"
            return slot.isAllDay ? base : "\(base) (\(LammahTime.shortName(slot)))"
        }.joined(separator: " · ") + (slots.isEmpty ? "" : " \(LammahDay.short(slots[slots.count - 1].day).split(separator: " ").last ?? "")")
    }

    var body: some View {
        LammahScreen(title: lammah.title, trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            LammahHeading(title: lammah.stage == .needsDecision ? "Almost there" : "Waiting for others")

            if lammah.availability[uid] != nil {
                Text("Your days").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    let count = lammah.availability[uid]?.count ?? 0
                    Text(count == 1 ? "1 day sent" : "\(count) days sent")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    Text(myDaysText).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                }
                .padding(Space.s16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Color.benah.borderDefault) }
            }

            VStack(spacing: Space.s8) {
                KeyValueRow(label: "Added their days", value: "\(added.count)", valueColor: Color.benah.success)
                KeyValueRow(label: "Still to add", value: "\(waiting.count + lammah.invitedIds.count)", valueColor: Color.benah.warning)
            }
            .benahCard()

            CardList(items: people.map { PersonID(id: $0) }) { person in
                PersonRow(initials: feed.initials(person.id), name: feed.name(person.id)) {
                    badge(for: person.id)
                }
            }

            if lammah.stage == .needsDecision {
                InfoBanner(text: "\(feed.firstName(lammah.hostId)) is looking at the best times and will let everyone know.", tone: .info)
            } else if waiting.count + lammah.invitedIds.count > 0 {
                let n = waiting.count + lammah.invitedIds.count
                InfoBanner(title: "Waiting for \(n) \(n == 1 ? "person" : "people")",
                           text: isHost
                            ? "You'll see the best times once everyone has added theirs. You can also look now with the replies so far."
                            : "\(feed.firstName(lammah.hostId)) will see the best days once everyone has added theirs. You can still change your days.",
                           tone: .warning)
            } else {
                InfoBanner(title: "Everyone has added their days",
                           text: isHost ? "See which times work for the group." : "\(feed.firstName(lammah.hostId)) will share the best times soon.",
                           tone: .success)
            }
        } bottom: {
            if isHost && lammah.stage == .collectingAvailability {
                Button(lammah.approach == .placeFirst ? "Start the date vote" : "See the best times") { showResults() }
                    .buttonStyle(.benah(.primary))
                    .disabled(added.isEmpty)
                Button("Edit my days") { navigator.push(.myDays(lammah.id)) }
                    .buttonStyle(.benah(.tertiary))
            } else if lammah.stage == .collectingAvailability {
                Button("Edit my days") { navigator.push(.myDays(lammah.id)) }
                    .buttonStyle(.benah(.primary))
            }
        }
    }

    @ViewBuilder
    private func badge(for id: String) -> some View {
        let hasAdded = lammah.availability[id] != nil
        if lammah.status(of: id) == .invited {
            StatusBadge("Invited", tone: .neutral)
        } else if id == lammah.hostId {
            StatusBadge(hasAdded ? "Host · added" : "Host · waiting", tone: hasAdded ? .success : .warning)
        } else {
            StatusBadge(hasAdded ? "Added" : "Waiting", tone: hasAdded ? .success : .warning)
        }
    }

    private func showResults() {
        var copy = lammah
        copy.dateOptions = copy.computeOptions()
        if copy.approach == .placeFirst {
            copy.stage = .dateVote
            copy.dateVotes = [:]
            copy.voteClosesAt = LammahDay.calendar.date(byAdding: .day, value: 3, to: .now)
            toasts.show("Date vote started")
        } else {
            copy.stage = .needsDecision
        }
        Task { await feed.save(copy) }
    }
}

/// Wraps a user id so it can be used in `CardList` (which needs Identifiable items).
struct PersonID: Identifiable, Hashable {
    let id: String
}
