// UpNextWidget.swift
// "Up next": the next step in each module (Jam'iya, Lammah, Qattah), colour-coded.
//   • Small:  only the most urgent item, big.
//   • Medium: one line per module (up to three).
//   • Large:  "This week", everything in the next 7 days by date, never an amount.
//   • Lock Screen (inline, rectangular, circular): the most urgent item, never an
//     amount (the same rule as Benah's notifications).
// Edit Widget → Module picks one module; "Most urgent" (the default) picks for you.
// The data comes from the app (Shared/UpNextSnapshot.swift). Lammah and Qattah lines
// only appear when there's something to show, so nothing breaks before they're built.

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Module picker (long-press the widget → Edit Widget)

enum UpNextModuleChoice: String, AppEnum {
    case mostUrgent, jamiya, lammah, qattah

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Module"
    static let caseDisplayRepresentations: [UpNextModuleChoice: DisplayRepresentation] = [
        .mostUrgent: "Most urgent", .jamiya: "Jam'iya", .lammah: "Lammah", .qattah: "Qattah",
    ]

    /// nil = any module.
    var module: UpNextModule? { UpNextModule(rawValue: rawValue) }
}

struct UpNextConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Up next"
    static let description = IntentDescription("Choose which module the widget shows.")

    @Parameter(title: "Module", default: .mostUrgent)
    var module: UpNextModuleChoice
}

// MARK: - Timeline

struct UpNextEntry: TimelineEntry {
    let date: Date
    /// nil = signed out, or the app hasn't saved anything yet.
    let snapshot: UpNextSnapshot?
    /// The module picked in Edit Widget; nil = most urgent.
    var module: UpNextModule? = nil

    /// What this widget may show, most urgent first. Never falls back to another module.
    var items: [UpNextItem] {
        (snapshot?.items ?? []).filter { module == nil || $0.module == module }
    }

    /// The large widget's list: late payments, the next 7 days, then things with no date.
    var weekItems: [UpNextItem] {
        (snapshot?.week ?? []).filter { item in
            guard module == nil || item.module == module else { return false }
            guard let itemDate = item.date else { return true }
            let days = UpNextFormat.days(from: date, to: itemDate)
            // A day that has passed only stays if there's still something to do.
            return days < 7 && (days >= 0 || item.step.needsAction)
        }
    }

    /// Said when `items` is empty.
    var emptyTitle: String {
        guard snapshot != nil else { return "Open Benah" }
        return switch module {
        case nil: "All caught up"
        case .jamiya: "No Jam'iya steps"
        case .lammah: "No Lammah plans"
        case .qattah: "No Qattah steps"
        }
    }
}

struct UpNextProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> UpNextEntry {
        UpNextEntry(date: .now, snapshot: .sample)
    }

    func snapshot(for configuration: UpNextConfiguration, in context: Context) async -> UpNextEntry {
        // The widget gallery shows sample data; a placed widget shows the real thing.
        let snapshot = context.isPreview ? (UpNextStore.load() ?? .sample) : UpNextStore.load()
        return UpNextEntry(date: .now, snapshot: snapshot, module: configuration.module.module)
    }

    func timeline(for configuration: UpNextConfiguration, in context: Context) async -> Timeline<UpNextEntry> {
        let snapshot = UpNextStore.load()
        // Redraw at each Bahrain midnight, so "Pay tomorrow" becomes "Pay today" by itself.
        var dates = [Date.now]
        var midnight = UpNextFormat.startOfDay(.now)
        for _ in 0..<3 {
            midnight = UpNextFormat.calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86_400)
            dates.append(midnight)
        }
        let entries = dates.map { UpNextEntry(date: $0, snapshot: snapshot, module: configuration.module.module) }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - Widget

struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        // Same kind as before, so widgets already placed keep working (as "Most urgent").
        AppIntentConfiguration(kind: UpNextStore.widgetKind, intent: UpNextConfiguration.self,
                               provider: UpNextProvider()) { entry in
            UpNextWidgetView(entry: entry)
                .containerBackground(for: .widget) { UpNextColors.background }
        }
        .configurationDisplayName("Up next")
        .description("Your next step in Jam'iya, Lammah and Qattah.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular, .accessoryCircular])
    }
}

struct UpNextWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UpNextEntry

    var body: some View {
        switch family {
        case .systemMedium: UpNextMediumView(entry: entry)
        case .systemLarge: ThisWeekView(entry: entry)
        case .accessoryInline: UpNextInlineView(entry: entry)
        case .accessoryRectangular: UpNextRectangularView(entry: entry)
        case .accessoryCircular: UpNextCircularView(entry: entry)
        default: UpNextSmallView(entry: entry)
        }
    }
}

// MARK: - Small

private struct UpNextSmallView: View {
    let entry: UpNextEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Up next")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UpNextColors.navy)
                Spacer(minLength: 4)
                if let item = entry.items.first {
                    ModuleChip(module: item.module)
                }
            }
            Spacer(minLength: 0)
            if let item = entry.items.first {
                let line = UpNextFormat.line(for: item, now: entry.date)
                Text(item.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(line.headline)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(UpNextColors.navy)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if let sub = line.sub {
                    Text(sub)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(line.urgent ? UpNextColors.urgent : UpNextColors.color(item.module))
                        .lineLimit(1)
                }
            } else {
                EmptyMessage(entry: entry)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Medium

private struct UpNextMediumView: View {
    let entry: UpNextEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Up next").font(.subheadline.weight(.bold))
                Spacer()
                Text(UpNextFormat.headerDate(entry.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            let items = entry.items
            if !items.isEmpty {
                // Two rows fit the medium widget with room to spare; three pushed the header
                // out of the top edge.
                VStack(spacing: 0) {
                    ForEach(Array(items.prefix(2).enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider() }
                        MediumRow(item: item, now: entry.date)
                    }
                }
                if items.count > 2 {
                    Text("+\(items.count - 2) more")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                EmptyMessage(entry: entry)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MediumRow: View {
    let item: UpNextItem
    let now: Date

    var body: some View {
        let line = UpNextFormat.line(for: item, now: now)
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(UpNextColors.color(item.module))
                .frame(width: 6, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Text("\(UpNextFormat.name(item.module)) · \(item.detail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(line.trailing)
                .font(.caption.weight(.semibold))
                .foregroundStyle(line.urgent ? UpNextColors.urgent : UpNextColors.color(item.module))
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Large: This week

private struct ThisWeekView: View {
    let entry: UpNextEntry

    var body: some View {
        let items = entry.weekItems
        if items.isEmpty {
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                Text(entry.snapshot == nil ? "Open Benah" : "Nothing this week")
                    .font(.headline)
                    .foregroundStyle(UpNextColors.navy)
                Text(entry.snapshot == nil ? "Sign in to see your week here." : "Enjoy the quiet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                Spacer(minLength: 0)
            }
        } else {
            // As many rows as fit: the widget is shorter on small iPhones, and rows are
            // taller with larger text. Otherwise the title is pushed out of the top edge.
            ViewThatFits(in: .vertical) {
                ForEach([5, 4, 3, 2, 1], id: \.self) { list(items, rows: $0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func list(_ items: [UpNextItem], rows: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            VStack(spacing: 0) {
                ForEach(Array(items.prefix(rows).enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 42) }
                    WeekRow(item: item, now: entry.date)
                }
            }
            if items.count > rows {
                Text("+\(items.count - rows) more")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var header: some View {
        HStack {
            Text("This week")
                .font(.headline)
                .foregroundStyle(UpNextColors.navy)
            Spacer()
            if let module = entry.module {
                ModuleChip(module: module)
            } else {
                Text(UpNextFormat.headerDate(entry.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

private struct WeekRow: View {
    let item: UpNextItem
    let now: Date

    var body: some View {
        let day = UpNextFormat.weekDay(item, now: now)
        HStack(spacing: 10) {
            UpNextIcon(module: item.module, size: 20)
                .foregroundStyle(UpNextColors.color(item.module))
                .frame(width: 32, height: 32)
                .background(UpNextColors.tint(item.module), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(UpNextFormat.weekStatus(item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let day {
                Text(day.text)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(day.urgent ? UpNextColors.urgent : UpNextColors.color(item.module))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(UpNextFormat.name(item.module)), \(item.title), \(UpNextFormat.weekStatus(item))\(day.map { ", \($0.text)" } ?? "")")
    }
}

// MARK: - Lock Screen
// iOS draws these in one tint, so they use weight and opacity, not module colours.

/// One line above the clock: "Office circle · Pay today".
private struct UpNextInlineView: View {
    let entry: UpNextEntry

    var body: some View {
        if let item = entry.items.first {
            let line = UpNextFormat.line(for: item, now: entry.date, lockScreen: true)
            // A long group name gives way, so the step itself is never cut off.
            ViewThatFits {
                Label("\(item.title) · \(line.trailing)", systemImage: UpNextFormat.icon(item.module))
                Label("\(UpNextFormat.name(item.module)) · \(line.trailing)", systemImage: UpNextFormat.icon(item.module))
                Label(line.trailing, systemImage: UpNextFormat.icon(item.module))
            }
        } else if entry.snapshot == nil {
            Label("Open Benah", systemImage: "person.2.fill")
        } else {
            Label(entry.emptyTitle, systemImage: entry.module.map(UpNextFormat.icon) ?? "checkmark.circle")
        }
    }
}

/// Module, group name, and what's next.
private struct UpNextRectangularView: View {
    let entry: UpNextEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let item = entry.items.first {
                header(item.module)
                ViewThatFits(in: .horizontal) {
                    Text(item.title).font(.headline)
                    Text(item.title).font(.subheadline.weight(.semibold))
                }
                .lineLimit(1)
                .widgetAccentable()
                status(for: item)
                    .font(.subheadline)
                    .lineLimit(1)
            } else {
                header(entry.module)
                Text(entry.emptyTitle)
                    .font(.headline)
                    .widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func header(_ module: UpNextModule?) -> some View {
        HStack(spacing: 4) {
            UpNextIcon(module: module, size: 13)
            Text(module.map(UpNextFormat.name) ?? "Benah")
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
    }

    /// "Starts today · 2 of 8 joined", or just "Starts today" when that's too long.
    private func status(for item: UpNextItem) -> some View {
        let line = UpNextFormat.line(for: item, now: entry.date, lockScreen: true)
        return ViewThatFits(in: .horizontal) {
            if item.step == .jamiyaStarts {
                Text("\(line.lockLine) · \(item.detail)")
                Text("\(line.lockLine) · \(item.detail)").font(.caption)
            }
            Text(line.lockLine)
        }
    }
}

/// The module's icon, inside a ring with how many joined, paid or voted.
/// No ring when there's nothing to count.
private struct UpNextCircularView: View {
    let entry: UpNextEntry

    var body: some View {
        if let item = entry.items.first {
            let line = UpNextFormat.line(for: item, now: entry.date, lockScreen: true)
            if let progress = item.progress, progress.total > 0 {
                let label = UpNextFormat.countLabel(item.step)
                Gauge(value: Double(min(progress.done, progress.total)), in: 0...Double(progress.total)) {
                    Text(label)
                } currentValueLabel: {
                    VStack(spacing: -1) {
                        UpNextIcon(module: item.module, size: 15)
                        Text("\(progress.done)/\(progress.total)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                        Text(label)
                            .font(.system(size: 9, weight: .medium))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(UpNextFormat.name(item.module)), \(item.title), \(line.lockLine), \(progress.done) of \(progress.total) \(label)")
            } else {
                badge(item.module, UpNextFormat.badgeText(item),
                      spoken: "\(UpNextFormat.name(item.module)), \(item.title), \(line.lockLine)")
            }
        } else if entry.snapshot == nil {
            badge(nil, "Open", spoken: "Open Benah")
        } else {
            badge(entry.module, entry.module == nil ? "Done" : "None", spoken: entry.emptyTitle)
        }
    }

    private func badge(_ module: UpNextModule?, _ text: String, spoken: String) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                UpNextIcon(module: module, size: 24)
                    .widgetAccentable()
                Text(text)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

// MARK: - Small pieces

/// The module's icon, the same drawing as the app's tab bar (Shared/ModuleIconShapes.swift).
struct UpNextIcon: View {
    /// nil = Benah itself.
    let module: UpNextModule?
    let size: CGFloat

    var body: some View {
        Group {
            switch module {
            case .jamiya: JamiyaIconShape()
            case .lammah: LammahIconShape()
            case .qattah: QattahIconShape()
            case nil: Image(systemName: "person.2.fill").resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct ModuleChip: View {
    let module: UpNextModule

    var body: some View {
        Text(UpNextFormat.name(module))
            .font(.caption2.weight(.bold))
            .foregroundStyle(UpNextColors.color(module))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(UpNextColors.tint(module), in: Capsule())
            .lineLimit(1)
    }
}

private struct EmptyMessage: View {
    let entry: UpNextEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.emptyTitle)
                .font(.headline)
                .foregroundStyle(UpNextColors.navy)
            Text(entry.snapshot == nil ? "Sign in to see your next steps here."
                                       : "Nothing to do right now.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Words and dates

/// What one item says, worked out at the moment the widget draws.
struct UpNextLine {
    /// Small widget's big text, e.g. "Pay today".
    var headline: String
    /// Small widget's line under it, e.g. "by 11:59 pm".
    var sub: String?
    /// Medium widget's right-hand text and the inline Lock Screen text.
    var trailing: String
    /// Rectangular Lock Screen line (no amounts).
    var lockLine: String
    /// Shown in red (due today or late).
    var urgent = false
}

enum UpNextFormat {
    /// Bahrain time, like the app (BenahTime), so a day never shifts on a phone abroad.
    static let timeZone = TimeZone(identifier: "Asia/Bahrain") ?? TimeZone(secondsFromGMT: 3 * 3600)!
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    static func days(from: Date, to: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(from), to: startOfDay(to)).day ?? 0
    }

    static func name(_ module: UpNextModule) -> String {
        switch module {
        case .jamiya: "Jam'iya"
        case .lammah: "Lammah"
        case .qattah: "Qattah"
        }
    }

    /// The line by the clock can only show SF Symbols; the other sizes draw UpNextIcon.
    static func icon(_ module: UpNextModule) -> String {
        switch module {
        case .jamiya: "arrow.triangle.2.circlepath"
        case .lammah: "person.3.fill"
        case .qattah: "chart.pie"
        }
    }

    /// The large widget's second line. The day is on the right, so it isn't repeated here.
    static func weekStatus(_ item: UpNextItem) -> String {
        switch item.step {
        case .payJamiya: "Payment due"
        case .jamiyaNextPayment: "Next payment"
        case .jamiyaStarts: "Starts · \(item.detail)"
        case .jamiyaInvitation: "New invitation"
        case .lammahAvailability: "Pick the days you're free"
        case .lammahDateVote: "Vote on a date"
        case .lammahVenueVote: "Vote on a place"
        case .lammahOuting: [item.date.flatMap(time), item.detail].compactMap { $0 }.joined(separator: " · ")
        case .qattahShare: "Your share to pay"
        case .qattahVote: "Vote on the money"
        }
    }

    /// "Today", "Tomorrow", "Sat 19", "Late"; nil for something with no date.
    static func weekDay(_ item: UpNextItem, now: Date) -> (text: String, urgent: Bool)? {
        guard let date = item.date else { return nil }
        switch days(from: now, to: date) {
        case ..<0: return ("Late", true)
        case 0: return ("Today", item.step == .payJamiya)
        case 1: return ("Tomorrow", false)
        default: return (format(date, "EEE d"), false)
        }
    }

    /// The word under the circle's count, e.g. "2/8 joined".
    static func countLabel(_ step: UpNextItem.Step) -> String {
        switch step {
        case .jamiyaStarts, .jamiyaInvitation: "joined"
        case .payJamiya, .jamiyaNextPayment, .qattahShare: "paid"
        case .lammahAvailability: "replied"
        case .lammahDateVote, .lammahVenueVote, .qattahVote: "voted"
        case .lammahOuting: "going"
        }
    }

    /// The word under the circle's icon when there's no count.
    static func badgeText(_ item: UpNextItem) -> String {
        switch item.step {
        case .jamiyaInvitation: "Invite"
        case .jamiyaStarts, .lammahOuting, .jamiyaNextPayment:
            item.date.map { format($0, "d MMM") } ?? "Soon"
        case .payJamiya, .qattahShare: "Pay"
        case .lammahAvailability: "Pick"
        case .lammahDateVote, .lammahVenueVote, .qattahVote: "Vote"
        }
    }

    /// "Wed 16 Dec"
    static func headerDate(_ date: Date) -> String { format(date, "EEE d MMM") }

    static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// "8 pm", "8:30 pm", or nil for a date with no time (00:00).
    static func time(_ date: Date) -> String? {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        guard parts.hour != 0 || parts.minute != 0 else { return nil }
        return format(date, parts.minute == 0 ? "h a" : "h:mm a").lowercased()
    }

    /// "today" / "tomorrow" / "Fri 18 Dec"
    static func day(_ date: Date, now: Date) -> String {
        switch days(from: now, to: date) {
        case 0: "today"
        case 1: "tomorrow"
        default: format(date, "EEE d MMM")
        }
    }

    /// "BHD 6.000" (fils → dinars with three decimals, thousands grouped).
    static func money(_ fils: Int) -> String {
        let number = NSNumber(value: Double(fils) / 1000)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 3
        formatter.maximumFractionDigits = 3
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        return "BHD \(formatter.string(from: number) ?? "\(fils)")"
    }

    static func line(for item: UpNextItem, now: Date, lockScreen: Bool = false) -> UpNextLine {
        switch item.step {
        case .payJamiya:
            guard let due = item.date else {
                return UpNextLine(headline: "Pay now", trailing: "Pay now", lockLine: "Payment due", urgent: true)
            }
            let daysLeft = days(from: now, to: due)
            if daysLeft < 0 {
                return UpNextLine(headline: "Payment late", sub: "was due \(day(due, now: now))",
                                  trailing: "Late", lockLine: "Payment late", urgent: true)
            }
            if daysLeft == 0 {
                return UpNextLine(headline: "Pay today", sub: "by 11:59 pm", trailing: "Pay today",
                                  lockLine: "Pay today by 11:59 pm", urgent: true)
            }
            if daysLeft == 1 {
                return UpNextLine(headline: "Pay tomorrow", sub: "by 11:59 pm tomorrow",
                                  trailing: "Pay tomorrow", lockLine: "Pay tomorrow")
            }
            let when = format(due, "d MMM")
            return UpNextLine(headline: "Pay by \(when)", sub: "in \(daysLeft) days",
                              trailing: "Pay by \(when)", lockLine: "Pay by \(format(due, "EEE d MMM"))")

        case .jamiyaNextPayment:
            let when = item.date.map { format($0, "d MMM") } ?? ""
            return UpNextLine(headline: "Paid", sub: "Next payment \(when)", trailing: "Next \(when)",
                              lockLine: "Paid · next \(when)")

        case .jamiyaStarts:
            guard let start = item.date else {
                return UpNextLine(headline: "Waiting", sub: item.detail, trailing: "Waiting",
                                  lockLine: "Waiting to start")
            }
            let text = switch days(from: now, to: start) {
            case ...0: "Starts today"
            case 1: "Starts tomorrow"
            default: "Starts \(format(start, "d MMM"))"
            }
            return UpNextLine(headline: text, sub: item.detail, trailing: text, lockLine: text)

        case .jamiyaInvitation:
            return UpNextLine(headline: "Invitation", sub: "Open Benah to reply", trailing: "Reply",
                              lockLine: "New invitation")

        case .lammahAvailability:
            return UpNextLine(headline: "Pick your days", sub: "when you're free", trailing: "Pick days",
                              lockLine: "Pick the days you're free")

        case .lammahDateVote:
            return UpNextLine(headline: "Vote on a date", trailing: "Vote", lockLine: "Vote on a date")

        case .lammahVenueVote:
            return UpNextLine(headline: "Vote on a place", trailing: "Vote", lockLine: "Vote on a place")

        case .lammahOuting:
            guard let date = item.date else {
                return UpNextLine(headline: "Confirmed", sub: item.detail, trailing: "Confirmed", lockLine: "Confirmed")
            }
            let dayText = day(date, now: now)
            var whenText: String = dayText.prefix(1).uppercased() + String(dayText.dropFirst())
            if let clock = time(date) { whenText += " \(clock)" }
            return UpNextLine(headline: whenText, sub: item.detail, trailing: whenText, lockLine: whenText)

        case .qattahShare:
            let amount = item.amountFils.map(money) ?? "Your share"
            return UpNextLine(headline: amount, sub: "your share to pay",
                              trailing: lockScreen ? "Your share" : amount,
                              lockLine: "Your share to pay")

        case .qattahVote:
            return UpNextLine(headline: "Vote", sub: "on the money", trailing: "Vote", lockLine: "Vote on the money")
        }
    }
}

// MARK: - Colours (the app's module colours, light and dark)

enum UpNextColors {
    static let background = Color(light: 0xFFFFFF, dark: 0x121417) // the app's charcoal
    static let charcoal = Color(light: 0x121417, dark: 0x121417) // the same in light mode
    static let navy = Color(light: 0x263D60, dark: 0x409CFF)
    static let urgent = Color(light: 0xB23F2A, dark: 0xFF6961)

    static func color(_ module: UpNextModule) -> Color {
        switch module {
        case .jamiya: Color(light: 0x7A3DAE, dark: 0xBF5AF2)
        case .lammah: Color(light: 0xB23F2A, dark: 0xFF6961)
        case .qattah: Color(light: 0x0F6E68, dark: 0x40C8E0)
        }
    }

    static func tint(_ module: UpNextModule) -> Color {
        switch module {
        case .jamiya: Color(light: 0xF3E9FA, dark: 0x3A2547)
        case .lammah: Color(light: 0xFCE9E4, dark: 0x492B2B)
        case .qattah: Color(light: 0xDDF1EF, dark: 0x233E45)
        }
    }
}

private extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

// MARK: - Sample data (widget gallery and previews)

extension UpNextSnapshot {
    static var sample: UpNextSnapshot {
        let today = UpNextFormat.startOfDay(.now)
        let sunday = UpNextFormat.calendar.date(byAdding: .day, value: 4, to: today)
        return UpNextSnapshot(items: [
            UpNextItem(id: "sample-jamiya", module: .jamiya, step: .payJamiya,
                       title: "Office circle", detail: "round 3 of 5", date: today,
                       progress: .init(done: 3, total: 5)),
            UpNextItem(id: "sample-lammah", module: .lammah, step: .lammahDateVote,
                       title: "Pool Day", detail: "vote on a date", date: sunday,
                       progress: .init(done: 4, total: 6)),
            UpNextItem(id: "sample-qattah", module: .qattah, step: .qattahShare,
                       title: "Dinner at Saffron", detail: "your share", amountFils: 6000,
                       progress: .init(done: 1, total: 4)),
        ], week: [
            UpNextItem(id: "week-jamiya", module: .jamiya, step: .payJamiya,
                       title: "Office circle", detail: "round 3 of 5", date: today),
            UpNextItem(id: "week-lammah", module: .lammah, step: .lammahOuting,
                       title: "Pool Day", detail: "Al Areen", date: sunday),
            UpNextItem(id: "week-qattah", module: .qattah, step: .qattahShare,
                       title: "Dinner at Saffron", detail: "your share"),
        ])
    }
}

#Preview("Small", as: .systemSmall) {
    UpNextWidget()
} timeline: {
    UpNextEntry(date: .now, snapshot: .sample)
}

#Preview("Medium", as: .systemMedium) {
    UpNextWidget()
} timeline: {
    UpNextEntry(date: .now, snapshot: .sample)
    UpNextEntry(date: .now, snapshot: UpNextSnapshot(items: []))
    UpNextEntry(date: .now, snapshot: nil)
    UpNextEntry(date: .now, snapshot: .sample, module: .qattah)
    UpNextEntry(date: .now, snapshot: UpNextSnapshot(items: []), module: .lammah)
}

private extension UpNextSnapshot {
    /// A busy week: 8 things, so the last row says "+3 more".
    static var sampleWeek: UpNextSnapshot {
        let today = UpNextFormat.startOfDay(.now)
        func day(_ days: Int, hour: Int = 0) -> Date { today.addingTimeInterval(Double(days * 24 + hour) * 3600) }
        return UpNextSnapshot(items: UpNextSnapshot.sample.items, week: [
            UpNextItem(id: "1", module: .jamiya, step: .payJamiya, title: "Office circle", detail: "round 3 of 5", date: day(0)),
            UpNextItem(id: "2", module: .lammah, step: .lammahOuting, title: "Pool Day", detail: "Al Areen", date: day(1, hour: 18)),
            UpNextItem(id: "3", module: .jamiya, step: .jamiyaStarts, title: "Fatoom's", detail: "2 of 8 joined", date: day(2)),
            UpNextItem(id: "4", module: .jamiya, step: .payJamiya, title: "Family savings circle 2027", detail: "round 1 of 8", date: day(5)),
            UpNextItem(id: "5", module: .lammah, step: .lammahDateVote, title: "Desert camp", detail: "vote on a date"),
            UpNextItem(id: "6", module: .qattah, step: .qattahShare, title: "Dinner at Saffron", detail: "your share"),
            UpNextItem(id: "7", module: .qattah, step: .qattahVote, title: "Gift for Sara", detail: "vote on the money"),
            UpNextItem(id: "8", module: .jamiya, step: .jamiyaInvitation, title: "Book Club", detail: "new invitation"),
        ])
    }
}

#Preview("Large", as: .systemLarge) {
    UpNextWidget()
} timeline: {
    UpNextEntry(date: .now, snapshot: .sampleWeek)
    UpNextEntry(date: .now, snapshot: .sampleWeek, module: .jamiya)
    UpNextEntry(date: .now, snapshot: UpNextSnapshot(items: [], week: []))
    UpNextEntry(date: .now, snapshot: nil)
}

// Lock Screen previews: pay today, starting today, a long name, all caught up, signed
// out; then with a module picked: Lammah, Qattah, an outing, and a module with nothing.
private extension UpNextEntry {
    static var lockScreenSamples: [UpNextEntry] {
        let today = UpNextFormat.startOfDay(.now)
        let starting = UpNextItem(id: "starts", module: .jamiya, step: .jamiyaStarts, title: "Fatoom's",
                                  detail: "2 of 8 joined", date: today, progress: .init(done: 2, total: 8))
        var long = starting
        long.title = "Family savings circle 2027"
        let outing = UpNextItem(id: "outing", module: .lammah, step: .lammahOuting, title: "Pool Day",
                                detail: "6 going", date: today.addingTimeInterval(3 * 86_400 + 20 * 3600))
        return [
            UpNextEntry(date: .now, snapshot: .sample),
            UpNextEntry(date: .now, snapshot: .init(items: [starting])),
            UpNextEntry(date: .now, snapshot: .init(items: [long])),
            UpNextEntry(date: .now, snapshot: .init(items: [])),
            UpNextEntry(date: .now, snapshot: nil),
            UpNextEntry(date: .now, snapshot: .sample, module: .lammah),
            UpNextEntry(date: .now, snapshot: .sample, module: .qattah),
            UpNextEntry(date: .now, snapshot: .init(items: [starting, outing]), module: .lammah),
            UpNextEntry(date: .now, snapshot: .init(items: [starting]), module: .lammah),
        ]
    }
}

#Preview("Lock Screen inline", as: .accessoryInline) {
    UpNextWidget()
} timeline: {
    for entry in UpNextEntry.lockScreenSamples { entry }
}

#Preview("Lock Screen rectangular", as: .accessoryRectangular) {
    UpNextWidget()
} timeline: {
    for entry in UpNextEntry.lockScreenSamples { entry }
}

#Preview("Lock Screen circular", as: .accessoryCircular) {
    UpNextWidget()
} timeline: {
    for entry in UpNextEntry.lockScreenSamples { entry }
}
