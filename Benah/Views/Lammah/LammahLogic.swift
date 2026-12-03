// LammahLogic.swift
// The "brain" of Lammah, kept apart from the screens so it is easy to read and test:
//   • turning day keys into text ("Fri 11 Dec", "Maghrib – Isha · 6:00 – 11:00 pm")
//   • finding the times that work for everyone (matching)
//   • counting votes
//   • splitting costs by weight (adult 1.0, child 0.5)

import Foundation

// MARK: - Days

enum LammahDay {
    /// Gregorian calendar, weeks start on Sunday (as in the Figma calendars).
    static var calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 1
        cal.locale = Locale(identifier: "en_GB")
        return cal
    }()

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = format
        return f
    }

    private static let keyFormatter = formatter("yyyy-MM-dd")
    private static let shortFormatter = formatter("EEE d MMM")          // Fri 11 Dec
    private static let longFormatter = formatter("EEEE d MMMM yyyy")    // Friday 11 December 2026
    private static let sheetFormatter = formatter("EEEE d MMMM")        // Friday 11 December
    private static let weekdayFormatter = formatter("EEE")              // Fri
    private static let monthFormatter = formatter("MMMM yyyy")          // December 2026
    private static let shortYearFormatter = formatter("EEE d MMM yyyy") // Tue 1 Dec 2026
    private static let timeFormatter = formatter("EEE d MMM 'at' h:mm a")

    static func key(_ date: Date) -> DayKey { keyFormatter.string(from: date) }
    static func date(_ key: DayKey) -> Date { keyFormatter.date(from: key) ?? .now }
    static var today: DayKey { key(.now) }

    static func short(_ key: DayKey) -> String { shortFormatter.string(from: date(key)) }
    static func long(_ key: DayKey) -> String { longFormatter.string(from: date(key)) }
    static func sheetTitle(_ key: DayKey) -> String { sheetFormatter.string(from: date(key)) }
    static func weekday(_ key: DayKey) -> String { weekdayFormatter.string(from: date(key)) }
    static func dayNumber(_ key: DayKey) -> String { String(calendar.component(.day, from: date(key))) }
    static func month(_ date: Date) -> String { monthFormatter.string(from: date) }
    static func shortWithYear(_ date: Date) -> String { shortYearFormatter.string(from: date) }
    static func dateAndTime(_ date: Date) -> String {
        timeFormatter.string(from: date).replacingOccurrences(of: "AM", with: "am").replacingOccurrences(of: "PM", with: "pm")
    }

    static func startOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    static func addMonths(_ n: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: n, to: date) ?? date
    }

    static func addDays(_ n: Int, to day: DayKey) -> DayKey {
        let start = date(day)
        return key(calendar.date(byAdding: .day, value: n, to: start) ?? start)
    }

    /// The weeks of a month as rows of 7 cells (nil = empty cell before the 1st / after the last day).
    static func weeks(of month: Date) -> [[DayKey?]] {
        let first = startOfMonth(month)
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [DayKey?] = Array(repeating: nil, count: leading)
        for offset in 0..<count {
            if let d = calendar.date(byAdding: .day, value: offset, to: first) { cells.append(key(d)) }
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
    }

    /// "Sun 6 – Sat 12 · Sun 13 · Wed 16": runs of days in a row are joined with a dash.
    static func summary(of keys: [DayKey]) -> String {
        let sorted = Array(Set(keys)).sorted()
        guard !sorted.isEmpty else { return "No days yet" }
        var runs: [[DayKey]] = []
        for key in sorted {
            if let last = runs.last?.last, addDays(1, to: last) == key {
                runs[runs.count - 1].append(key)
            } else {
                runs.append([key])
            }
        }
        let parts = runs.map { run -> String in
            if run.count == 1 { return short(run[0]) }
            let first = run[0], last = run[run.count - 1]
            let sameMonth = calendar.component(.month, from: date(first)) == calendar.component(.month, from: date(last))
            let start = sameMonth ? "\(weekday(first)) \(dayNumber(first))" : short(first)
            return "\(start) – \(short(last))"
        }
        return parts.joined(separator: " · ")
    }

    /// "13 – 19 Dec" (used in invitation lines).
    static func range(of keys: [DayKey]) -> String {
        let sorted = keys.sorted()
        guard let first = sorted.first, let last = sorted.last else { return "" }
        if first == last { return short(first) }
        let lastText = shortFormatter.string(from: date(last)).split(separator: " ").dropFirst().joined(separator: " ")
        return "\(dayNumber(first)) – \(lastText)"
    }
}

// MARK: - Times

enum LammahTime {
    /// "6:00 pm", "8:00 am"
    static func clock(_ hour: Int, withSuffix: Bool = true) -> String {
        let h = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "am" : "pm"
        return withSuffix ? "\(h):00 \(suffix)" : "\(h):00"
    }

    /// "6:00 – 11:00 pm" or "8:00 am – 11:00 pm"
    static func span(_ start: Int, _ end: Int) -> String {
        let samePeriod = (start < 12) == (end < 12)
        return samePeriod ? "\(clock(start, withSuffix: false)) – \(clock(end))" : "\(clock(start)) – \(clock(end))"
    }

    /// Splits parts into runs that follow each other (Maghrib + Isha are one run).
    static func runs(_ parts: [DayPart]) -> [[DayPart]] {
        let all = DayPart.allCases
        var runs: [[DayPart]] = []
        for part in Array(Set(parts)).sorted() {
            if let last = runs.last?.last, let i = all.firstIndex(of: last), i + 1 < all.count, all[i + 1] == part {
                runs[runs.count - 1].append(part)
            } else {
                runs.append([part])
            }
        }
        return runs
    }

    /// "Maghrib – Isha · 6:00 – 11:00 pm", "Isha · 8:00 – 11:00 pm" or "All day".
    static func describe(_ slot: DaySlot, allDayHours: Bool = false, withLength: Bool = false) -> String {
        if slot.isAllDay {
            return allDayHours ? "All day · \(span(8, 23))" : "All day"
        }
        let pieces = runs(slot.parts).map { run -> String in
            let name = run.count == 1 ? run[0].name : "\(run[0].name) – \(run[run.count - 1].name)"
            return "\(name) · \(span(run[0].hours.start, run[run.count - 1].hours.end))"
        }
        var text = pieces.joined(separator: ", ")
        if withLength { text += " · \(length(slot.parts)) hours" }
        return text
    }

    /// Short name only: "Maghrib – Isha", "Isha", "All day".
    static func shortName(_ slot: DaySlot) -> String {
        if slot.isAllDay { return "All day" }
        return runs(slot.parts).map { run in
            run.count == 1 ? run[0].name : "\(run[0].name) – \(run[run.count - 1].name)"
        }.joined(separator: ", ")
    }

    /// Text in the time sheet: "Maghrib + Isha · 6:00 – 11:00 pm".
    static func sheetSummary(_ parts: Set<DayPart>) -> String {
        if parts.isEmpty || parts.count == DayPart.allCases.count { return "All day · \(span(8, 23))" }
        let sorted = parts.sorted()
        let names = sorted.map(\.name).joined(separator: " + ")
        let spans = runs(sorted).map { span($0[0].hours.start, $0[$0.count - 1].hours.end) }.joined(separator: ", ")
        return "\(names) · \(spans)"
    }

    static func length(_ parts: [DayPart]) -> Int {
        let resolved = parts.isEmpty ? DayPart.allCases : parts
        return Set(resolved).reduce(0) { $0 + $1.hours.end - $1.hours.start }
    }

    /// Short caption inside a calendar cell, e.g. "6–11pm" or "All day".
    static func cellCaption(_ slot: DaySlot) -> String {
        if slot.isAllDay { return "All day" }
        let sorted = slot.resolvedParts
        guard let first = sorted.first, let last = sorted.last else { return "" }
        let s = first.hours.start, e = last.hours.end
        let h = { (x: Int) in x % 12 == 0 ? 12 : x % 12 }
        return "\(h(s))–\(h(e))\(e < 12 ? "am" : "pm")"
    }
}

// MARK: - People, stages and matching

extension Lammah {
    func status(of userId: String) -> MemberStatus? {
        if userId == hostId { return .joined }
        return memberStatus[userId]
    }

    /// People who accepted (the host is always in).
    var joinedIds: [String] {
        participantIds.filter { status(of: $0) == .joined }
    }

    var invitedIds: [String] {
        participantIds.filter { status(of: $0) == .invited }
    }

    /// Everyone still part of it (joined + waiting to accept).
    var activeIds: [String] {
        participantIds.filter { status(of: $0) != .declined }
    }

    func isHost(_ userId: String?) -> Bool { userId == hostId }

    /// Joined members who already added their days.
    var respondedIds: [String] {
        joinedIds.filter { availability[$0] != nil }
    }

    var candidateDayKeys: [DayKey] { candidateDays.map(\.day).sorted() }

    func candidateSlot(_ day: DayKey) -> DaySlot? { candidateDays.first { $0.day == day } }

    /// Is `userId` free on this day for every part of `parts`?
    func isFree(_ userId: String, day: DayKey, parts: [DayPart]) -> Bool {
        guard let slots = availability[userId], let slot = slots.first(where: { $0.day == day }) else { return false }
        let theirs = Set(slot.resolvedParts)
        let needed = parts.isEmpty ? DayPart.allCases : parts
        return needed.allSatisfy { theirs.contains($0) }
    }

    /// The best window on each offered day, best first.
    /// People first: the longest run of parts that the most people can make.
    /// Place first: the place's own slot, with who can come.
    func computeOptions() -> [DateOption] {
        let people = respondedIds
        var options: [DateOption] = []

        for day in candidateDays {
            let windows: [[DayPart]]
            if approach == .placeFirst {
                windows = [day.parts]
            } else {
                // Try every run of parts in the day and keep the best.
                let parts = day.resolvedParts
                var all: [[DayPart]] = []
                for start in parts.indices {
                    for end in start..<parts.count {
                        let run = Array(parts[start...end])
                        if LammahTime.runs(run).count == 1 { all.append(run) }
                    }
                }
                windows = all
            }
            let scored = windows.map { window -> DateOption in
                let free = people.filter { isFree($0, day: day.day, parts: window) }
                return DateOption(day: day.day, parts: window, availableIds: free,
                                  unavailableIds: people.filter { !free.contains($0) })
            }
            if let best = scored.max(by: { a, b in
                if a.availableIds.count != b.availableIds.count { return a.availableIds.count < b.availableIds.count }
                return LammahTime.length(a.parts) < LammahTime.length(b.parts)
            }), !best.availableIds.isEmpty {
                options.append(best)
            }
        }

        return options.sorted { a, b in
            if a.availableIds.count != b.availableIds.count { return a.availableIds.count > b.availableIds.count }
            if LammahTime.length(a.parts) != LammahTime.length(b.parts) { return LammahTime.length(a.parts) > LammahTime.length(b.parts) }
            return a.day < b.day
        }
    }

    /// Options that every person who replied can make.
    func fullMatches(in options: [DateOption]) -> [DateOption] {
        options.filter { $0.unavailableIds.isEmpty }.sorted { $0.day < $1.day }
    }

    // MARK: Votes

    func dateVoteCount(_ option: DateOption) -> Int {
        dateVotes.values.filter { $0 == option.id }.count
    }

    /// Options with the most votes (more than one = a tie).
    var dateLeaders: [DateOption] {
        let top = dateOptions.map(dateVoteCount).max() ?? 0
        guard top > 0 else { return [] }
        return dateOptions.filter { dateVoteCount($0) == top }
    }

    func venueVoteCount(_ venue: Venue) -> Int {
        venueVotes.values.filter { $0 == venue.id }.count
    }

    var leadingVenue: Venue? {
        let best = venues.max { venueVoteCount($0) < venueVoteCount($1) }
        guard let best, venueVoteCount(best) > 0 else { return nil }
        return best
    }

    // MARK: Attendance

    func attendance(of userId: String) -> Attendance {
        attendance[userId] ?? Attendance(going: true, children: 0)
    }

    /// People who count for attendance: joined, and free on the confirmed date if we know it.
    var goingIds: [String] {
        joinedIds.filter { attendance(of: $0).going }
    }

    var notGoingIds: [String] {
        joinedIds.filter { !attendance(of: $0).going }
    }

    var childrenGoing: Int {
        goingIds.reduce(0) { $0 + attendance(of: $1).children }
    }

    // MARK: Text for the home list

    var dateLine: String {
        guard let option = confirmedOption else { return "" }
        return LammahDay.short(option.day)
    }

    var placeName: String { confirmedVenue?.name ?? "" }
}

// MARK: - Costs

/// How a cost is shared out (CostBreakdownReview).
struct CostBreakdown {
    struct Row: Identifiable {
        let userId: String
        let adults: Int
        let children: Int
        let amount: Money
        var id: String { userId }
    }

    let costs: LammahCosts
    let adults: Int
    let children: Int
    let rows: [Row]

    /// Total number of shares (adults × 1.0 + children × weight, or people for an equal split).
    let totalShares: Double

    var oneShare: Money { share(of: costs.total) }
    var venuePerShare: Money { share(of: costs.venuePrice) }
    var insurancePerShare: Money { share(of: costs.insurance ?? .zero) }
    var childShare: Money { Money(fils: Int((Double(oneShare.fils) * costs.childWeight).rounded())) }

    private func share(of amount: Money) -> Money {
        guard totalShares > 0 else { return .zero }
        return Money(fils: Int((Double(amount.fils) / totalShares).rounded()))
    }

    init(lammah: Lammah, costs: LammahCosts) {
        self.costs = costs
        let going = lammah.goingIds
        let adults = going.count
        let children = going.reduce(0) { $0 + lammah.attendance(of: $1).children }
        self.adults = adults
        self.children = children

        let weighted = costs.split == .weighted
        let shares = weighted ? Double(adults) + Double(children) * costs.childWeight : Double(adults + children)
        totalShares = shares

        rows = going.map { id in
            let kids = lammah.attendance(of: id).children
            let mine = weighted ? 1 + Double(kids) * costs.childWeight : Double(1 + kids)
            let amount = shares > 0 ? Int((Double(costs.total.fils) * mine / shares).rounded()) : 0
            return Row(userId: id, adults: 1, children: kids, amount: Money(fils: amount))
        }
    }

    func amount(for userId: String) -> Money {
        rows.first { $0.userId == userId }?.amount ?? .zero
    }

    /// "Weighted · child = 0.5" or "Equal · 6 people"
    var splitText: String {
        costs.split == .weighted
            ? "Weighted · child = \(CostBreakdown.weightText(costs.childWeight))"
            : "Equal · \(adults + children) people"
    }

    static func weightText(_ w: Double) -> String {
        String(format: "%.1f", w)
    }

    static func householdText(children: Int) -> String {
        switch children {
        case 0: "1 adult"
        case 1: "1 adult + 1 child"
        default: "1 adult + \(children) children"
        }
    }
}

extension Money {
    /// Reads what someone typed, e.g. "180", "180.5" or "180.000", as an amount in BHD.
    init?(parsing text: String) {
        let cleaned = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, let value = Decimal(string: cleaned), value >= 0 else { return nil }
        let fils = NSDecimalNumber(decimal: value * 1000).intValue
        self.init(fils: fils)
    }

    /// "180.000" (no currency), for text fields.
    var plainText: String { "\(fils / 1000).\(String(format: "%03ld", fils % 1000))" }
}

// MARK: - Join codes

enum LammahCode {
    /// "LMH-5T2C": easy to read out loud (no 0/O or 1/I).
    static func make() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return "LMH-" + String((0..<4).map { _ in letters.randomElement() ?? "A" })
    }
}
