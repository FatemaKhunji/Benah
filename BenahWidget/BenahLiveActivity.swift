// BenahLiveActivity.swift
// Today's deadline in the Dynamic Island and on the Lock Screen: a Jam'iya payment due
// today, or a Lammah outing today. Never an amount.
// The app starts and ends it: Benah/Services/LiveActivitySync.swift.

import ActivityKit
import SwiftUI
import WidgetKit

struct BenahLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BenahActivityAttributes.self) { context in
            // Always dark, like the Dynamic Island. In light mode iOS can draw the card with
            // white text on a background tint that is still white, so nothing can be read.
            LiveActivityCard(context: context)
                .environment(\.colorScheme, .dark)
                .activityBackgroundTint(UpNextColors.charcoal)
        } dynamicIsland: { context in
            let attributes = context.attributes
            let color = UpNextColors.color(attributes.module)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ModuleLabel(attributes: attributes)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.kindText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveActivityDetails(context: context)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 8) // clear of the rounded corners
                }
            } compactLeading: {
                UpNextIcon(module: attributes.module, size: 20)
                    .foregroundStyle(color)
                    .padding(.leading, 2)
            } compactTrailing: {
                Countdown(context: context)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 58)
                    .minimumScaleFactor(0.8)
            } minimal: {
                UpNextIcon(module: attributes.module, size: 18)
                    .foregroundStyle(color)
            }
            .keylineTint(color)
        }
    }
}

// MARK: - Pieces

private struct LiveActivityCard: View {
    let context: ActivityViewContext<BenahActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ModuleLabel(attributes: context.attributes)
                Spacer()
                Text(context.kindText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LiveActivityDetails(context: context)
        }
        .padding(16)
    }
}

/// Group name and count on the left, the countdown on the right, the paid bar under them.
private struct LiveActivityDetails: View {
    let context: ActivityViewContext<BenahActivityAttributes>

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.groupName)
                        .font(.headline)
                        .lineLimit(1)
                    if let count = context.state.countLabel {
                        Text(count)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Countdown(context: context)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .frame(width: 136)
            }
            if let progress = context.state.progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(UpNextColors.color(context.attributes.module))
                    .accessibilityHidden(true) // the count says the same
            }
        }
    }
}

private struct ModuleLabel: View {
    let attributes: BenahActivityAttributes

    var body: some View {
        HStack(spacing: 5) {
            UpNextIcon(module: attributes.module, size: 18)
            Text(UpNextFormat.name(attributes.module))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(UpNextColors.color(attributes.module))
    }
}

/// "5:12:04", counting by itself: to the payment deadline, or to the outing's start and
/// then its end. "Today" for an outing with no time.
private struct Countdown: View {
    let context: ActivityViewContext<BenahActivityAttributes>

    var body: some View {
        Group {
            // At the start iOS marks it stale and redraws it, so this moves on to the end.
            let now = Date.now
            let target = context.isUnderway ? (context.attributes.end ?? now) : context.attributes.deadline
            if target <= now {
                Text("Ended")
            } else if context.attributes.hasTime {
                Text(timerInterval: now...target, countsDown: true)
            } else {
                Text("Today")
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private extension ActivityViewContext<BenahActivityAttributes> {
    /// `isStale` too: iOS may redraw a moment before the exact start.
    var isUnderway: Bool {
        guard let end = attributes.end else { return false }
        return isStale || attributes.isUnderway(at: .now) || end <= .now
    }

    var kindText: String {
        switch attributes.kind {
        case .payment: "Payment day"
        case .outing: !attributes.hasTime ? "Outing today" : isUnderway ? "Ends in" : "Starts in"
        }
    }
}

// MARK: - Previews

private extension BenahActivityAttributes {
    static let samplePayment = BenahActivityAttributes(kind: .payment, groupId: "1", groupName: "Office circle",
                                                       deadline: .now.addingTimeInterval(5 * 3600 + 724))
    static let sampleOuting = BenahActivityAttributes(kind: .outing, groupId: "2", groupName: "Pool Day",
                                                      deadline: .now.addingTimeInterval(2 * 3600),
                                                      end: .now.addingTimeInterval(5 * 3600))
    static let sampleUnderway = BenahActivityAttributes(kind: .outing, groupId: "3", groupName: "Pool Day",
                                                        deadline: .now.addingTimeInterval(-7 * 3600),
                                                        end: .now.addingTimeInterval(8 * 3600))
}

private extension BenahActivityAttributes.ContentState {
    static let paid = Self(countLabel: "3 of 5 paid", progress: 0.6)
    static let going = Self(countLabel: "5 going")
}

#Preview("Lock Screen", as: .content, using: BenahActivityAttributes.samplePayment) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.paid
}

#Preview("Lock Screen, outing", as: .content, using: BenahActivityAttributes.sampleOuting) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.going
}

#Preview("Lock Screen, outing under way", as: .content, using: BenahActivityAttributes.sampleUnderway) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.going
}

#Preview("Compact", as: .dynamicIsland(.compact), using: BenahActivityAttributes.samplePayment) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.paid
}

#Preview("Expanded", as: .dynamicIsland(.expanded), using: BenahActivityAttributes.samplePayment) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.paid
}

#Preview("Minimal", as: .dynamicIsland(.minimal), using: BenahActivityAttributes.samplePayment) {
    BenahLiveActivity()
} contentStates: {
    BenahActivityAttributes.ContentState.paid
}
