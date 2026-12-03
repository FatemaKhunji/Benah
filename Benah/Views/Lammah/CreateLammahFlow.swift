// CreateLammahFlow.swift
// Creating a Lammah (Figma rows 1 and 5):
//   People first: Basics → Pick dates → Who is invited? → When are you free? → Check your times
//   Place first:  Basics → Choose the place → When is the place free? → Who is invited?
//
// 📘 Learning note
// The answers live in one `CreateLammahDraft` object shared by every step, so going
// back keeps what you typed. Nothing is saved until the last button.

import SwiftUI
import Observation

@Observable
@MainActor
final class CreateLammahDraft {
    var title = ""
    var details = ""
    var approach: Lammah.PlanningApproach = .dateFirst

    // People first
    var candidateDays: Set<DayKey> = []
    /// The organiser's own free times: day → parts (empty = all day).
    var myTimes: [DayKey: [DayPart]] = [:]

    // Place first
    var placeName = ""
    var mapLink = ""
    var placeHasCosts = false
    var placeCosts = CostDraft()
    /// day → the parts the place is free (empty = all day).
    var venueSlots: [DayKey: [DayPart]] = [:]

    // Invitees
    var inviteeOrder: [String] = []
    var invited: Set<String> = []
    var sources: [String: String] = [:]

    func add(people: [(id: String, source: String)]) {
        for person in people where !inviteeOrder.contains(person.id) {
            inviteeOrder.append(person.id)
            invited.insert(person.id)
            sources[person.id] = person.source
        }
    }
}

enum CreateStep: Hashable {
    case pickDates, choosePlace, venueSlots, invite, availability, review
}

struct CreateLammahFlow: View {
    let onCreated: (String) -> Void

    @Environment(AppSession.self) private var session
    @Environment(LammahFeed.self) private var feed
    @Environment(ToastCenter.self) private var toasts
    @State private var draft = CreateLammahDraft()
    @State private var path: [CreateStep] = []
    @State private var isSaving = false

    var body: some View {
        NavigationStack(path: $path) {
            CreateBasicsView(draft: draft) {
                path.append(draft.approach == .dateFirst ? .pickDates : .choosePlace)
            }
            .navigationDestination(for: CreateStep.self) { step in
                switch step {
                case .pickDates:
                    CreatePickDatesView(draft: draft) { path.append(.invite) }
                case .choosePlace:
                    CreateChoosePlaceView(draft: draft) { path.append(.venueSlots) }
                case .venueSlots:
                    CreateVenueSlotsView(draft: draft) { path.append(.invite) }
                case .invite:
                    CreateInviteView(draft: draft, isSaving: isSaving) {
                        if draft.approach == .dateFirst {
                            path.append(.availability)
                        } else {
                            Task { await create() }
                        }
                    }
                case .availability:
                    CreateAvailabilityView(draft: draft) { path.append(.review) }
                case .review:
                    CreateReviewView(draft: draft, isSaving: isSaving,
                                     onAddDay: { path.removeLast() },
                                     onCreate: { Task { await create() } })
                }
            }
        }
    }

    private func create() async {
        guard let uid = session.userId, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        let invitees = draft.inviteeOrder.filter { draft.invited.contains($0) }
        var lammah = Lammah(id: feed.newId(),
                            title: draft.title.trimmingCharacters(in: .whitespaces),
                            details: draft.details.trimmingCharacters(in: .whitespacesAndNewlines),
                            hostId: uid,
                            participantIds: [uid] + invitees,
                            approach: draft.approach,
                            joinCode: LammahCode.make())
        lammah.memberStatus[uid] = .joined
        lammah.memberSource[uid] = "Organiser"
        for id in invitees {
            lammah.memberStatus[id] = .invited
            lammah.memberSource[id] = draft.sources[id]
        }

        switch draft.approach {
        case .dateFirst:
            lammah.candidateDays = draft.candidateDays.sorted().map { DaySlot(day: $0) }
            lammah.availability[uid] = draft.myTimes.keys.sorted().map { DaySlot(day: $0, parts: draft.myTimes[$0] ?? []) }
        case .placeFirst:
            let slots = draft.venueSlots.keys.sorted().map { DaySlot(day: $0, parts: draft.venueSlots[$0] ?? []) }
            lammah.candidateDays = slots
            lammah.availability[uid] = slots // the organiser can make every time they offered
            let venue = Venue(id: feed.newId(), name: draft.placeName.trimmingCharacters(in: .whitespaces),
                              mapLink: draft.mapLink.trimmingCharacters(in: .whitespaces),
                              suggestedBy: uid,
                              costs: draft.placeHasCosts ? draft.placeCosts.costs : nil)
            lammah.venues = [venue]
            lammah.confirmedVenueId = venue.id
        }

        await feed.save(lammah)
        toasts.show("\(lammah.title) created · code \(lammah.joinCode)")
        onCreated(lammah.id)
    }
}

// MARK: - Basics

struct CreateBasicsView: View {
    @Bindable var draft: CreateLammahDraft
    let onNext: () -> Void
    @State private var showErrors = false

    var body: some View {
        LammahScreen(title: "New Lammah", leading: .close) {
            LammahHeading(title: "What are you planning?")
            BenahTextField(label: "Lammah name", text: $draft.title, placeholder: "Family Winter Camp", isRequired: true,
                           error: showErrors && draft.title.trimmingCharacters(in: .whitespaces).isEmpty ? "Give your Lammah a name" : nil)
            BenahTextArea(label: "Description (optional)", text: $draft.details,
                          placeholder: "A relaxed evening at a winter camp with the whole family.")
            Text("How would you like to plan?").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                .padding(.top, Space.s4)
            approachCard(.dateFirst, icon: .users, title: "People first",
                         text: "Find a date that suits everyone, then choose the place.")
            approachCard(.placeFirst, icon: .pin, title: "Place first",
                         text: "Choose the place, then find a date that suits everyone.")
        } bottom: {
            Button(draft.approach == .dateFirst ? "Choose dates" : "Choose the place") {
                if draft.title.trimmingCharacters(in: .whitespaces).isEmpty {
                    showErrors = true
                } else {
                    onNext()
                }
            }
            .buttonStyle(.benah(.primary))
        }
    }

    private func approachCard(_ approach: Lammah.PlanningApproach, icon: BenahIcon, title: String, text: String) -> some View {
        let selected = draft.approach == approach
        return Button { draft.approach = approach } label: {
            HStack(spacing: Space.s12) {
                IconTile(icon: icon, tint: selected ? Color.benah.bgSurface : Color.benah.lammahTint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s8)
                RadioView(isSelected: selected)
            }
            .padding(Space.s16)
            .background(selected ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(selected ? Color.benah.lammah : Color.benah.borderDefault, lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Pick dates (people first)

/// Months shown when picking new days: this month and the next five.
private var upcomingMonths: [Date] {
    let start = LammahDay.startOfMonth(.now)
    return (0..<6).map { LammahDay.addMonths($0, to: start) }
}

/// Today and earlier can't be picked.
private func isPickable(_ day: DayKey) -> Bool { day > LammahDay.today }

struct CreatePickDatesView: View {
    @Bindable var draft: CreateLammahDraft
    let onNext: () -> Void

    var body: some View {
        LammahScreen(title: "New Lammah") {
            LammahHeading(title: "When could it happen?",
                          subtitle: "Tap every day that could work — they don't need to be in a row. Use the box on the left to pick a whole week.")
            LammahCalendar(months: upcomingMonths, showsWeekColumn: true, legend: LammahCalendar.LegendItem.pickLegend,
                           style: { day in
                               guard isPickable(day) else { return .plain }
                               return draft.candidateDays.contains(day) ? .selected(caption: nil) : .available
                           },
                           onTap: { day in
                               guard isPickable(day) else { return }
                               if draft.candidateDays.contains(day) { draft.candidateDays.remove(day) } else { draft.candidateDays.insert(day) }
                           },
                           onWeek: { days in
                               if days.allSatisfy({ draft.candidateDays.contains($0) }) {
                                   draft.candidateDays.subtract(days)
                               } else {
                                   draft.candidateDays.formUnion(days)
                               }
                           })
            SelectedDaysSummary(count: draft.candidateDays.count, keys: Array(draft.candidateDays))
        } bottom: {
            Button("Invite people", action: onNext)
                .buttonStyle(.benah(.primary))
                .disabled(draft.candidateDays.isEmpty)
        }
    }
}

/// "9 days selected · Sun 6 – Sat 12 · Sun 13 · Wed 16"
struct SelectedDaysSummary: View {
    let count: Int
    let keys: [DayKey]
    var label: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label ?? (count == 1 ? "1 day selected" : "\(count) days selected"))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Text(count == 0 ? "Tap the days that could work" : LammahDay.summary(of: keys))
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Color.benah.borderDefault)
        }
    }
}

// MARK: - Invite

struct CreateInviteView: View {
    @Bindable var draft: CreateLammahDraft
    var isSaving = false
    let onNext: () -> Void
    @State private var showAddPeople = false

    var body: some View {
        LammahScreen(title: "New Lammah") {
            LammahHeading(title: "Who is invited?")
            InviteeList(ids: draft.inviteeOrder, selected: $draft.invited, sources: draft.sources) {
                showAddPeople = true
            }
            InviteCountBanner(count: draft.invited.count)
        } bottom: {
            Button(draft.approach == .dateFirst ? "Your availability" : (isSaving ? "Creating…" : "Create Lammah"),
                   action: onNext)
                .buttonStyle(.benah(.primary))
                .disabled(draft.invited.isEmpty || isSaving)
        }
        .sheet(isPresented: $showAddPeople) {
            AddPeopleSheet(excluded: Set(draft.inviteeOrder)) { draft.add(people: $0) }
        }
    }
}

// MARK: - The organiser's own availability (people first)

struct CreateAvailabilityView: View {
    @Bindable var draft: CreateLammahDraft
    let onNext: () -> Void
    @Environment(ToastCenter.self) private var toasts
    @State private var editingDay: EditingDay?

    var body: some View {
        LammahScreen(title: "New Lammah") {
            LammahHeading(title: "When are you free?",
                          subtitle: "Tap the days you can make it, then pick the parts of the day that suit you — or all day. You can choose several.")
            LammahCalendar(months: lammahMonths(from: draft.candidateDays.min() ?? LammahDay.today,
                                                to: draft.candidateDays.max() ?? LammahDay.today),
                           legend: [.init(swatch: .selected, label: "Your availability"),
                                    .init(swatch: .available, label: "Picked days")],
                           style: { day in
                               if let parts = draft.myTimes[day] {
                                   return .selected(caption: LammahTime.cellCaption(DaySlot(day: day, parts: parts)))
                               }
                               return draft.candidateDays.contains(day) ? .available : .plain
                           },
                           onTap: { day in
                               if draft.candidateDays.contains(day) {
                                   editingDay = EditingDay(id: day)
                               } else {
                                   toasts.show("Only the days the organiser picked can be marked", tone: .info)
                               }
                           })
            if !draft.myTimes.isEmpty {
                TimesList(slots: draft.myTimes.keys.sorted().map { DaySlot(day: $0, parts: draft.myTimes[$0] ?? []) }) {
                    editingDay = EditingDay(id: $0)
                }
            }
        } bottom: {
            Button("Review availability", action: onNext)
                .buttonStyle(.benah(.primary))
                .disabled(draft.myTimes.isEmpty)
        }
        .sheet(item: $editingDay) { item in
            let day = item.id
            TimeRangeSheet(day: day, initialParts: draft.myTimes[day] ?? [], canRemove: draft.myTimes[day] != nil,
                           onSave: { draft.myTimes[day] = $0 },
                           onRemove: { draft.myTimes[day] = nil })
        }
    }
}

/// A day being edited in the time sheet (`.sheet(item:)` needs something Identifiable).
struct EditingDay: Identifiable {
    let id: DayKey
}

/// Clock tile + "Fri 11 Dec / Maghrib – Isha · 6:00 – 11:00 pm" + edit button.
struct TimesList: View {
    let slots: [DaySlot]
    var allDayHours = false
    let onEdit: (DayKey) -> Void

    var body: some View {
        CardList(items: slots) { slot in
            HStack(spacing: Space.s12) {
                IconTile(icon: .clock)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LammahDay.short(slot.day)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(LammahTime.describe(slot, allDayHours: allDayHours))
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                Button { onEdit(slot.day) } label: {
                    BenahIconView(.edit, size: 16)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(LammahDay.short(slot.day))")
            }
        }
    }
}

struct CreateReviewView: View {
    @Bindable var draft: CreateLammahDraft
    var isSaving = false
    let onAddDay: () -> Void
    let onCreate: () -> Void
    @State private var editingDay: EditingDay?

    var body: some View {
        LammahScreen(title: "Your availability") {
            LammahHeading(title: "Check your times", subtitle: "You can still change these after the Lammah is created.")
            TimesList(slots: draft.myTimes.keys.sorted().map { DaySlot(day: $0, parts: draft.myTimes[$0] ?? []) }) {
                editingDay = EditingDay(id: $0)
            }
        } bottom: {
            Button(isSaving ? "Creating…" : "Create Lammah", action: onCreate)
                .buttonStyle(.benah(.primary))
                .disabled(draft.myTimes.isEmpty || isSaving)
            Button("Add another day", action: onAddDay)
                .buttonStyle(.benah(.tertiary))
        }
        .sheet(item: $editingDay) { item in
            let day = item.id
            TimeRangeSheet(day: day, initialParts: draft.myTimes[day] ?? [],
                           onSave: { draft.myTimes[day] = $0 },
                           onRemove: { draft.myTimes[day] = nil })
        }
    }
}

// MARK: - Place first

struct CreateChoosePlaceView: View {
    @Bindable var draft: CreateLammahDraft
    let onNext: () -> Void
    @State private var showErrors = false

    var body: some View {
        LammahScreen(title: "New Lammah") {
            LammahHeading(title: "Choose the place")
            PlaceFields(name: $draft.placeName, mapLink: $draft.mapLink,
                        hasCosts: $draft.placeHasCosts, costs: $draft.placeCosts,
                        linkHelper: "So everyone can find it. We can't see the place's bookings, so you'll add its free dates next.",
                        showErrors: showErrors)
        } bottom: {
            Button("Add free dates") {
                let nameMissing = draft.placeName.trimmingCharacters(in: .whitespaces).isEmpty
                if nameMissing || (draft.placeHasCosts && !draft.placeCosts.isValid) {
                    showErrors = true
                } else {
                    onNext()
                }
            }
            .buttonStyle(.benah(.primary))
        }
    }
}

struct CreateVenueSlotsView: View {
    @Bindable var draft: CreateLammahDraft
    let onNext: () -> Void
    @State private var editingDay: EditingDay?

    var body: some View {
        LammahScreen(title: "New Lammah") {
            LammahHeading(title: "When is the place free?",
                          subtitle: "Tap the days the place is available, then set the time for each. Members can only choose from these.")
            LammahCalendar(months: upcomingMonths, showsWeekColumn: true, legend: LammahCalendar.LegendItem.pickLegend,
                           style: { day in
                               guard isPickable(day) else { return .plain }
                               return draft.venueSlots[day] != nil ? .selected(caption: nil) : .available
                           },
                           onTap: { day in
                               guard isPickable(day) else { return }
                               if draft.venueSlots[day] == nil { draft.venueSlots[day] = [] }
                               editingDay = EditingDay(id: day)
                           },
                           onWeek: { days in
                               if days.allSatisfy({ draft.venueSlots[$0] != nil }) {
                                   for d in days { draft.venueSlots[d] = nil }
                               } else {
                                   for d in days where draft.venueSlots[d] == nil { draft.venueSlots[d] = [] }
                               }
                           })
            if !draft.venueSlots.isEmpty {
                TimesList(slots: draft.venueSlots.keys.sorted().map { DaySlot(day: $0, parts: draft.venueSlots[$0] ?? []) },
                          allDayHours: true) { editingDay = EditingDay(id: $0) }
            }
        } bottom: {
            Button("Invite people", action: onNext)
                .buttonStyle(.benah(.primary))
                .disabled(draft.venueSlots.isEmpty)
        }
        .sheet(item: $editingDay) { item in
            let day = item.id
            TimeRangeSheet(day: day, initialParts: draft.venueSlots[day] ?? [],
                           onSave: { draft.venueSlots[day] = $0 },
                           onRemove: { draft.venueSlots[day] = nil })
        }
    }
}
