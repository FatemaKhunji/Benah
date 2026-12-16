// UpNextWidget.swift
// "Up next": the next step in each module (Jam'iya, Lammah, Qattah), colour-coded.
//   • Small:  only the most urgent item, big.
//   • Medium: one line per module (up to three).
//   • Lock Screen inline + rectangular: the most urgent item, never an amount
//     (the same rule as Benah's notifications).
// The data comes from the app (Shared/UpNextSnapshot.swift). Lammah and Qattah lines
// only appear when there's something to show, so nothing breaks before they're built.

import SwiftUI
import WidgetKit

// MARK: - Timeline

struct UpNextEntry: TimelineEntry {
    let date: Date
    /// nil = signed out, or the app hasn't saved anything yet.
    let snapshot: UpNextSnapshot?
}

struct UpNextProvider: TimelineProvider {
    func placeholder(in context: Context) -> UpNextEntry {
        UpNextEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (UpNextEntry) -> Void) {
        // The widget gallery shows sample data; a placed widget shows the real thing.
        let snapshot = context.isPreview ? (UpNextStore.load() ?? .sample) : UpNextStore.load()
        completion(UpNextEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpNextEntry>) -> Void) {
        let snapshot = UpNextStore.load()
        // Redraw at each Bahrain midnight, so "Pay tomorrow" becomes "Pay today" by itself.
        var dates = [Date.now]
        var midnight = UpNextFormat.startOfDay(.now)
        for _ in 0..<3 {
            midnight = UpNextFormat.calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86_400)
            dates.append(midnight)
        }
        let entries = dates.map { UpNextEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Widget

struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: UpNextStore.widgetKind, provider: UpNextProvider()) { entry in
            UpNextWidgetView(entry: entry)
                .containerBackground(for: .widget) { UpNextColors.background }
        }
        .configurationDisplayName("Up next")
        .description("Your next step in Jam'iya, Lammah and Qattah.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
    }
}

struct UpNextWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UpNextEntry

    var body: some View {
        switch family {
        case .systemMedium: UpNextMediumView(entry: entry)
        case .accessoryInline: UpNextInlineView(entry: entry)
        case .accessoryRectangular: UpNextRectangularView(entry: entry)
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
                if let item = entry.snapshot?.items.first {
                    ModuleChip(module: item.module)
                }
            }
            Spacer(minLength: 0)
            if let item = entry.snapshot?.items.first {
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
                EmptyMessage(snapshot: entry.snapshot)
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
            if let items = entry.snapshot?.items, !items.isEmpty {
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
                EmptyMessage(snapshot: entry.snapshot)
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

// MARK: - Lock Screen

private struct UpNextInlineView: View {
    let entry: UpNextEntry

    var body: some View {
        if let item = entry.snapshot?.items.first {
            let line = UpNextFormat.line(for: item, now: entry.date, lockScreen: true)
            Text("\(item.title): \(line.trailing)")
        } else {
            Text(entry.snapshot == nil ? "Benah" : "Benah: all caught up")
        }
    }
}

private struct UpNextRectangularView: View {
    let entry: UpNextEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let item = entry.snapshot?.items.first {
                let line = UpNextFormat.line(for: item, now: entry.date, lockScreen: true)
                Text("Up next · \(UpNextFormat.name(item.module))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(line.lockLine)
                    .font(.subheadline)
                    .lineLimit(1)
            } else {
                Text("Up next").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(entry.snapshot == nil ? "Open Benah" : "All caught up").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetAccentable()
    }
}

// MARK: - Small pieces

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
    let snapshot: UpNextSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot == nil ? "Open Benah" : "All caught up")
                .font(.headline)
                .foregroundStyle(UpNextColors.navy)
            Text(snapshot == nil ? "Sign in to see your next steps here."
                                 : "Nothing to do in your groups right now.")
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
                                  lockLine: "Pay by 11:59 pm", urgent: true)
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
                       title: "Office circle", detail: "round 3 of 5", date: today),
            UpNextItem(id: "sample-lammah", module: .lammah, step: .lammahDateVote,
                       title: "Pool Day", detail: "vote on a date", date: sunday),
            UpNextItem(id: "sample-qattah", module: .qattah, step: .qattahShare,
                       title: "Dinner at Saffron", detail: "your share", amountFils: 6000),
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
}

#Preview("Lock Screen", as: .accessoryRectangular) {
    UpNextWidget()
} timeline: {
    UpNextEntry(date: .now, snapshot: .sample)
}
