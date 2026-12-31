// LammahSupport.swift
// Small helpers and shared pieces for the Lammah screens:
//   • how a Lammah is grouped on the Lammah tab, and its text for cards
//   • how a day's times are written ("Night", "Asr – Maghrib"), without clock hours
//   • LammahCalendar: the month grid used to pick days (Figma Create-PickDates,
//     AvailabilityCalendar, PlaceFirst-VenueSlots)
//   • DayTimesSheet: pick the parts of one day (Figma TimeRangeForADay)
//   • DayTimesList: the list of picked days under the calendar, each with an edit button
//
// Every day is worked out in Bahrain time (BenahTime), like the Jam'iya screens.

import SwiftUI

// MARK: - Grouping on the Lammah tab

enum LammahListGroup { case invitation, planning, upcoming, completed }

extension Lammah {
    func isHost(_ userId: String?) -> Bool { userId == hostId }

    func listGroup(for uid: String?) -> LammahListGroup {
        if let uid, invitedIds.contains(uid) { return .invitation }
        switch stage {
        case .collectingAvailability, .dateVote, .venueVote: return .planning
        // The date and place are both decided: "upcoming" until it is over, also while the host
        // still has to add costs or confirm everything.
        case .confirmed, .completed: return isOver ? .completed : .upcoming
        }
    }

    /// People who have accepted (the host included).
    var memberCount: Int { participantIds.count - invitedIds.count }

    /// "13 – 19 Dec" from the first to the last candidate day, or nil when there are none.
    var dateRangeText: String? {
        guard let first = candidateDates.min(), let last = candidateDates.max() else { return nil }
        let day = Date.FormatStyle.dateTime.day().inBahrain
        let dayMonth = Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain
        if BenahTime.calendar.isDate(first, inSameDayAs: last) { return first.formatted(dayMonth) }
        let sameMonth = BenahTime.calendar.isDate(first, equalTo: last, toGranularity: .month)
        return "\(first.formatted(sameMonth ? day : dayMonth)) – \(last.formatted(dayMonth))"
    }

    /// Badge on the card, e.g. "Picking days".
    var stageText: String {
        switch stage {
        case .collectingAvailability: "Picking days"
        case .dateVote: "Date vote"
        case .venueVote: "Choosing place"
        case .confirmed, .completed: isCancelled ? "Cancelled" : isOver ? "Completed" : (isFinalised ? "Fully confirmed" : "Confirming")
        }
    }

    var stageTone: BadgeTone {
        switch stage {
        case .collectingAvailability, .dateVote, .venueVote: .lammah
        case .confirmed, .completed: isCancelled ? .neutral : .success
        }
    }
}

// MARK: - Writing times

extension DayPart {
    /// The two general times that are made of two prayer times each.
    static let afternoon: Set<DayPart> = [.dhuhr, .asr]
    static let night: Set<DayPart> = [.maghrib, .isha]
}

extension Array where Element == DayPart {
    /// The parts in order, grouped into runs that follow on (Maghrib + Isha = one run).
    private var runs: [[DayPart]] {
        var result: [[DayPart]] = []
        for part in Set(self).sorted() {
            if let last = result.last?.last, last.endHour == part.startHour {
                result[result.count - 1].append(part)
            } else {
                result.append([part])
            }
        }
        return result
    }

    /// "Night", "Afternoon", or the prayer times, e.g. "Asr – Maghrib".
    var summary: String {
        guard isTimeSet else { return "No time set" }
        if Set(self) == DayPart.afternoon { return "Afternoon" }
        if Set(self) == DayPart.night { return "Night" }
        let names = runs.map { run in
            run.count == 1 ? run[0].name : "\(run[0].name) – \(run[run.count - 1].name)"
        }
        return names.joined(separator: ", ")
    }
}

extension Date {
    /// "Fri 11 Dec"
    var lammahShortDay: String {
        formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).inBahrain)
    }

    /// "Friday 11 December"
    var lammahLongDay: String {
        formatted(Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).inBahrain)
    }
}

// MARK: - Icon tile

struct LammahIconTile: View {
    var icon: BenahIcon = .lammah
    var size: CGFloat = 44

    var body: some View {
        BenahIconView(icon, size: size * 0.5)
            .foregroundStyle(Color.benah.lammah)
            .frame(width: size, height: size)
            .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Date tile

/// "DEC 30": red when the day is one I picked, grey when it isn't.
struct LammahDayTile: View {
    let day: Date
    let isMine: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(day.formatted(Date.FormatStyle.dateTime.month(.abbreviated).inBahrain).uppercased())
                .benahFont(.labelS)
                .foregroundStyle(isMine ? Color.benah.lammah : Color.benah.textSecondary)
            Text(day.formatted(Date.FormatStyle.dateTime.day().inBahrain))
                .benahFont(.title3)
                .foregroundStyle(isMine ? Color.benah.lammah : Color.benah.textPrimary)
        }
        .frame(minWidth: 44, minHeight: 46)
        .background(isMine ? Color.benah.lammahTint : Color.benah.bgSunken,
                    in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        // "Wednesday" alone doesn't say which one.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.lammahShortDay)
    }
}

// MARK: - Quick answers around a free-days calendar

/// "Proposed dates" above the calendar, with "Select all" (or "Clear all" once all are picked).
struct LammahProposedHeader: View {
    let allSelected: Bool
    let onSelectAll: () -> Void
    let onClearAll: () -> Void

    var body: some View {
        HStack {
            Text("Proposed dates")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s8)
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    if allSelected { onClearAll() } else { onSelectAll() }
                }
            } label: {
                Text(allSelected ? "Clear all" : "Select all")
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// "Your times" above the picked days: adding a time is never required.
struct LammahYourTimesHeader: View {
    var body: some View {
        HStack {
            Text("Your times")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s8)
            Text("Optional")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }
}

/// The two answers that aren't days, as quiet buttons side by side. Only one can be on, and
/// tapping it again turns it off.
struct LammahAnswerOptions: View {
    @Binding var noneWork: Bool
    @Binding var notSure: Bool

    var body: some View {
        HStack(spacing: Space.s8) {
            choice("None work for me", icon: .calendarMinus, isOn: noneWork) {
                noneWork.toggle()
                if noneWork { notSure = false }
            }
            Divider().frame(height: 20)
            choice("Not sure yet", icon: .clock, isOn: notSure) {
                notSure.toggle()
                if notSure { noneWork = false }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func choice(_ title: String, icon: BenahIcon, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            HStack(spacing: 6) {
                BenahIconView(icon, size: 16)
                Text(title)
                    .benahFont(.labelM)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isOn ? Color.benah.brandNavy : Color.benah.textSecondary)
            .padding(.horizontal, Space.s12)
            .frame(minHeight: 44)
            .background(isOn ? Color.benah.brandNavyTint : Color.clear,
                        in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The line above the main button: what will be sent.
struct LammahAnswerStatus: View {
    let selected: Int
    let total: Int
    let noneWork: Bool
    let notSure: Bool

    private var text: String {
        if noneWork { return "None of these days work for you" }
        if notSure { return "You'll be told what's decided." }
        return "\(selected) of \(total) \(total == 1 ? "day" : "days") selected"
    }

    var body: some View {
        Text(text)
            .benahFont(.captionStrong)
            .foregroundStyle(Color.benah.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - How the cost is shared

/// "How should it be split?": two cards side by side, each saying what it means,
/// so the choice can be made at a glance with one tap.
struct LammahSplitPicker: View {
    @Binding var split: VenueCost.Split
    /// Weighted: children younger than this pay half.
    @Binding var childAgeLimit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("How should it be split?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: Space.s12) {
                option(.equal, icon: .users, title: "Equal", text: "Everyone pays the same")
                option(.weighted, icon: .child, title: "Weighted", text: "Children under \(childAgeLimit) pay half")
            }
            .fixedSize(horizontal: false, vertical: true)
            if split == .weighted { ageCard }
        }
        .animation(.snappy(duration: 0.2), value: split)
    }

    /// Only with a weighted split: who counts as a child.
    private var ageCard: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack(spacing: Space.s12) {
                LammahIconTile(icon: .childFace, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Child age limit")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("Half-price eligibility")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                CompactStepper(value: $childAgeLimit, range: VenueCost.childAgeRange, label: "Child age limit")
            }
            Text("Children younger than \(childAgeLimit) pay half a share.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    private func option(_ value: VenueCost.Split, icon: BenahIcon, title: String, text: String) -> some View {
        let isSelected = split == value
        return Button { split = value } label: {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    BenahIconView(icon, size: 20).foregroundStyle(Color.benah.lammah)
                    Spacer()
                    RadioView(isSelected: isSelected)
                }
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(text)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - List of people

/// Names in a white card, for the "See who" lists.
struct LammahPeopleCard: View {
    let people: [String]
    let myId: String?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(people.enumerated()), id: \.element) { index, id in
                HStack(spacing: Space.s12) {
                    AvatarView(initials: MemberNames.shared.name(id).initials)
                    Text(MemberNames.shared.display(id, me: myId))
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.s12)
                .accessibilityElement(children: .combine)
                .overlay(alignment: .bottom) { if index < people.count - 1 { Divider() } }
            }
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s4)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .elevation(.card)
    }
}

// MARK: - Calendar

/// The short line under today's number, on every Lammah calendar.
struct LammahTodayUnderline: View {
    var color: Color = Color.benah.brandNavy

    var body: some View {
        Capsule().fill(color).frame(width: 16, height: 2)
    }
}

/// A month of days to tap. The screen decides which days can be tapped, which are picked
/// and what happens on a tap, so the same grid works for every Lammah calendar.
struct LammahCalendar: View {
    /// `.compact`: tighter spacing, for "When are you free?" and "Edit free days".
    enum Style { case standard, compact }
    var style: Style = .standard

    /// Any day in the month being shown.
    @Binding var month: Date
    /// Show the "All" column of checkboxes that pick a whole week.
    var showsWeekBoxes: Bool = false
    let isEnabled: (Date) -> Bool
    let isSelected: (Date) -> Bool
    let onTap: (Date) -> Void
    /// Called with every tappable day of the week and whether it should now be picked.
    var onToggleWeek: ([Date], Bool) -> Void = { _, _ in }
    var selectedLegend: String = "Selected"
    var availableLegend: String = "Available"
    /// How many people picked a day, shown with its number. nil = no counts on this calendar.
    var pickCount: ((Date) -> Int)? = nil
    /// Grey circles mark the days that can be tapped. Off when every coming day can be.
    var highlightsEnabled: Bool = true

    private var calendar: Calendar { BenahTime.calendar }
    private var isCompact: Bool { style == .compact }

    private var firstOfMonth: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
    }

    private var firstOfThisMonth: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: BenahTime.today)) ?? BenahTime.today
    }

    private var canGoBack: Bool { firstOfMonth > firstOfThisMonth }
    private var canGoForward: Bool {
        guard let limit = calendar.date(byAdding: .month, value: LammahRules.monthsAhead, to: firstOfThisMonth) else { return false }
        return firstOfMonth < limit
    }

    /// Full weeks (Sunday first) covering the month, so the first and last week also hold the
    /// days that belong to the months either side.
    private var weeks: [[Date]] {
        guard let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else { return [] }
        let leading = calendar.component(.weekday, from: firstOfMonth) - 1 // Sunday = 1
        let count = (leading + range.count + 6) / 7 * 7
        let cells = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0 - leading, to: firstOfMonth) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    private func isInShownMonth(_ day: Date) -> Bool {
        calendar.isDate(day, equalTo: firstOfMonth, toGranularity: .month)
    }

    private let weekdayLetters = ["S", "M", "T", "W", "T", "F", "S"]

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? Space.s8 : Space.s12) {
            header
            HStack(spacing: 4) {
                if showsWeekBoxes {
                    Text("All").frame(width: 32)
                }
                ForEach(0..<7, id: \.self) { index in
                    Text(weekdayLetters[index]).frame(maxWidth: .infinity)
                }
            }
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityHidden(true)

            VStack(spacing: isCompact ? 2 : 6) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 4) {
                        if showsWeekBoxes { weekBox(week) }
                        ForEach(week, id: \.self) { day in
                            // Other months' days stay hidden. A whole week still picks them,
                            // and they show as picked when you move to their month.
                            if isInShownMonth(day) { cell(day) } else { Color.clear.frame(maxWidth: .infinity, minHeight: 44) }
                        }
                    }
                }
            }
            legend
                .padding(.top, isCompact ? Space.s4 : 0)
        }
        .padding(isCompact ? Space.s12 : Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private var header: some View {
        HStack {
            Text(firstOfMonth.formatted(Date.FormatStyle.dateTime.month(.wide).year().inBahrain))
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Spacer()
            monthButton(.back, enabled: canGoBack, label: "Previous month", by: -1)
            monthButton(.chevron, enabled: canGoForward, label: "Next month", by: 1)
        }
    }

    private func monthButton(_ icon: BenahIcon, enabled: Bool, label: String, by step: Int) -> some View {
        Button {
            if let next = calendar.date(byAdding: .month, value: step, to: firstOfMonth) { month = next }
        } label: {
            BenahIconView(icon, size: 14)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: isCompact ? 32 : 36, height: isCompact ? 32 : 36)
                .background(Color.benah.bgSunken, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func weekBox(_ week: [Date]) -> some View {
        let days = week.filter(isEnabled)
        let allPicked = !days.isEmpty && days.allSatisfy(isSelected)
        return CheckboxView(isChecked: Binding(get: { allPicked }, set: { onToggleWeek(days, $0) }))
            .frame(width: 32, height: 44)
            .disabled(days.isEmpty)
            .opacity(days.isEmpty ? 0.4 : 1)
            .accessibilityLabel("Whole week")
    }

    private func cell(_ day: Date) -> some View {
        let enabled = isEnabled(day)
        let selected = isSelected(day)
        let isToday = calendar.isDate(day, inSameDayAs: BenahTime.today)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { onTap(day) }
        } label: {
            VStack(spacing: 0) {
                Text("\(calendar.component(.day, from: day))")
                    .benahFont(.bodyMStrong)
                if enabled, let count = pickCount?(day), count > 0 {
                    Text("\(count)")
                        .benahFont(.labelS)
                }
            }
            .foregroundStyle(selected ? Color.benah.textOnBrand
                             : isToday ? Color.benah.brandNavy
                             : (enabled ? Color.benah.textPrimary : Color.benah.textTertiary))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.lammahSolid)
                } else if enabled {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.benah.bgSunken)
                }
            }
            // Today is underlined, whether or not it can be picked.
            .overlay(alignment: .bottom) {
                if isToday {
                    LammahTodayUnderline(color: selected ? Color.benah.textOnBrand : Color.benah.brandNavy)
                        .padding(.bottom, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(isToday ? "Today, \(day.lammahLongDay)" : day.lammahLongDay)
        .accessibilityValue(enabled ? pickCount.map { "picked by \($0(day))" } ?? "" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var legend: some View {
        HStack(spacing: Space.s16) {
            legendItem(Color.benah.lammahSolid, selectedLegend)
            if highlightsEnabled { legendItem(Color.benah.bgSunken, availableLegend) }
            if showsWeekBoxes { legendItem(Color.benah.brandNavySolid, "Whole week") }
            HStack(spacing: 6) {
                LammahTodayUnderline().frame(height: 12, alignment: .bottom)
                Text("Today").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
    }
}

// MARK: - Times for one day

/// Bottom sheet: add a time to a day, if you want to (Figma TimeRangeForADay). Picking nothing
/// leaves the day as it was: no time, or the times that were offered.
struct DayTimesSheet: View {
    let day: Date
    let initial: [DayPart]
    /// The parts of this day that can be picked. Anything else is not shown at all
    /// (a day offered only at Asr never lists Isha).
    var allowed: [DayPart] = DayPart.allCases
    let onSave: ([DayPart]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var parts: Set<DayPart> = []

    /// The height of everything on the sheet, so it opens no taller than that.
    @State private var height: CGFloat = 320

    private var allowedSet: Set<DayPart> { Set(allowed) }

    var body: some View {
        // Scrolls only if large text makes it taller than the screen.
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add a time (optional)")
                            .benahFont(.title2)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text(day.lammahLongDay)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        BenahIconView(.close, size: 16)
                            .foregroundStyle(Color.benah.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(Color.benah.bgSunken, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(parts.isEmpty ? noPickTitle : "Selected time")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    Text(parts.isEmpty ? noPickText : selectedText)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s12)
                .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .accessibilityElement(children: .combine)

                ChipFlow(spacing: Space.s8) {
                    ForEach(allowed.sorted(), id: \.self) { part in
                        timeChip(part)
                    }
                }

                Button("Save") {
                    // Nothing picked = no change to what was offered.
                    onSave((parts.isEmpty ? allowedSet : parts).sorted())
                    dismiss()
                }
                .buttonStyle(.benah(.primary))
            }
            .padding(Space.s20)
            .padding(.top, Space.s8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .onAppear {
            // Only a time that was actually chosen starts selected.
            let chosen = Set(initial).intersection(allowedSet)
            parts = chosen == allowedSet ? [] : chosen
        }
    }

    private func timeChip(_ part: DayPart) -> some View {
        BenahChip(part.name, isSelected: parts.contains(part)) {
            if parts.contains(part) {
                parts.remove(part)
            } else {
                parts.insert(part)
            }
            return
        }
    }

    /// Some times were offered for this day (so picking nothing keeps those).
    private var hasOfferedTimes: Bool { allowed.isTimeSet }
    private var noPickTitle: String { hasOfferedTimes ? "Offered time" : "Time" }
    private var noPickText: String { hasOfferedTimes ? allowed.summary : "No time set" }

    /// "Maghrib + Isha".
    private var selectedText: String {
        if parts == Set(DayPart.allCases) { return "Any time" }
        return Array(parts).sorted().map(\.name).joined(separator: " + ")
    }
}

/// Lays chips out in rows, moving to the next row when one is full.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - List of picked days

/// "Fri 11 Dec · Night  ✎" rows in a card. A day without a time
/// gets an "Add time" button.
struct DayTimesList: View {
    let items: [DayTimes]
    /// false = nothing to choose on that day (only one time was offered), so no pencil.
    var canEdit: (DayTimes) -> Bool = { _ in true }
    let onEdit: (DayTimes) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.day) { index, item in
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .clock, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.day.lammahShortDay)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if item.parts.isTimeSet {
                            Text(item.parts.summary)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    Spacer(minLength: Space.s8)
                    if canEdit(item) && !item.parts.isTimeSet {
                        Button("Add time") { onEdit(item) }
                            .buttonStyle(.benah(.secondary, size: .small))
                            .accessibilityLabel("Add a time for \(item.day.lammahLongDay), optional")
                    } else if canEdit(item) {
                        Button { onEdit(item) } label: {
                            BenahIconView(.edit, size: 16)
                                .foregroundStyle(Color.benah.textPrimary)
                                .frame(width: 40, height: 40)
                                .background(Color.benah.bgSunken, in: Circle())
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change times for \(item.day.lammahLongDay)")
                    }
                }
                .padding(.vertical, Space.s12)
                .overlay(alignment: .bottom) { if index < items.count - 1 { Divider() } }
            }
        }
        .padding(.horizontal, Space.s16)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

// MARK: - Choosing a day or time that doesn't suit me

/// What I'm about to choose although I didn't say I'm free then.
struct LammahUnsuitableChoice {
    let title: String
    let message: String
    /// The button that goes ahead anyway.
    let confirm: String
    let action: @MainActor () async -> Void

    static func day(_ day: Date, confirm: String, action: @escaping @MainActor () async -> Void) -> LammahUnsuitableChoice {
        LammahUnsuitableChoice(title: "This date doesn't suit you",
                               message: "You didn't say you're free on \(day.lammahShortDay). \(confirm) anyway?",
                               confirm: confirm, action: action)
    }

    static func time(_ part: DayPart, confirm: String, action: @escaping @MainActor () async -> Void) -> LammahUnsuitableChoice {
        LammahUnsuitableChoice(title: "This time doesn't suit you",
                               message: "You didn't say you're free at \(part.name). \(confirm) anyway?",
                               confirm: confirm, action: action)
    }
}

extension View {
    /// Asks before going ahead with a `LammahUnsuitableChoice`.
    func lammahUnsuitableAlert(_ choice: Binding<LammahUnsuitableChoice?>) -> some View {
        alert(choice.wrappedValue?.title ?? "",
              isPresented: Binding(get: { choice.wrappedValue != nil }, set: { if !$0 { choice.wrappedValue = nil } }),
              presenting: choice.wrappedValue) { item in
            Button(item.confirm) { Task { await item.action() } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
    }
}
