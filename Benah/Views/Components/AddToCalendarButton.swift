// AddToCalendarButton.swift
//
// Purpose: one small shared icon button for the top bar of a screen: "Add to Calendar".
// With one choice, a tap adds it. With several choices (Jam'iya: this payment or all
// the remaining ones), a tap opens a small menu. The result shows as a toast.
// Events already added are remembered (CalendarAddedLog), so nothing is added twice.
//
// 📘 Learning note: @State remembers things for as long as the button is on screen.
// `changes` is bumped after an add, which makes SwiftUI redraw the icon.
//
// Jam'iya has the same thing inside the "⋯" menu: CalendarMenuItem.

import SwiftUI

struct AddToCalendarButton: View {
    let choices: [CalendarChoice]

    @State private var adder = CalendarAdder()
    @Environment(ToastCenter.self) private var toasts

    init(draft: CalendarEventDraft) {
        self.choices = [.single(draft)]
    }

    var body: some View {
        let everythingAdded = adder.hasAdded(choices)
        CalendarChoices(choices: choices, adder: adder, toasts: toasts) {
            Image(systemName: everythingAdded ? "calendar.badge.checkmark" : "calendar.badge.plus")
        }
        .accessibilityLabel(everythingAdded ? "Added to Calendar" : "Add to Calendar")
        .accessibilityHint("Adds this date to your Calendar with reminders")
    }
}

/// "Add to calendar" inside a menu. The menu's own view keeps the adder, because this one is gone
/// as soon as the menu closes.
struct CalendarMenuItem: View {
    /// None: there is nothing to add (yet), so it's dimmed.
    let choices: [CalendarChoice]
    let adder: CalendarAdder
    let toasts: ToastCenter

    var body: some View {
        if choices.isEmpty {
            Button {} label: { Label("Add to calendar", systemImage: "calendar") }.disabled(true)
        } else {
            let everythingAdded = adder.hasAdded(choices)
            CalendarChoices(choices: choices, adder: adder, toasts: toasts) {
                Label(everythingAdded ? "Added to calendar" : "Add to calendar",
                      systemImage: everythingAdded ? "calendar.badge.checkmark" : "calendar")
            }
        }
    }
}

/// One choice: a button. More: a menu with each of them.
private struct CalendarChoices<Icon: View>: View {
    let choices: [CalendarChoice]
    let adder: CalendarAdder
    let toasts: ToastCenter
    @ViewBuilder let icon: Icon

    var body: some View {
        let _ = adder.changes
        Group {
            if choices.count > 1 {
                let visible = adder.notYetAdded(choices)
                Menu {
                    if visible.isEmpty {
                        Button("Everything is already added") {}
                            .disabled(true)
                    } else {
                        ForEach(visible) { choice in
                            Button(adder.label(for: choice)) { Task { await adder.add(choice, toasts: toasts) } }
                        }
                    }
                } label: {
                    icon
                }
            } else if let only = choices.first {
                Button {
                    Task { await adder.add(only, toasts: toasts) }
                } label: {
                    icon
                }
            }
        }
        .disabled(adder.isAdding || adder.hasAdded(choices))
    }
}

/// Adds the dates, remembers them and says how it went.
@MainActor @Observable
final class CalendarAdder {
    private(set) var isAdding = false
    private(set) var changes = 0

    @ObservationIgnored private let service = CalendarService()
    @ObservationIgnored private let log = CalendarAddedLog()

    /// Everything the biggest choice would add is already in the Calendar.
    func hasAdded(_ choices: [CalendarChoice]) -> Bool {
        let _ = changes
        guard let biggest = choices.max(by: { $0.drafts.count < $1.drafts.count }) else { return false }
        return log.notYetAdded(biggest.drafts).isEmpty
    }

    /// Choices that still have something to add.
    func notYetAdded(_ choices: [CalendarChoice]) -> [CalendarChoice] {
        choices.filter { !log.notYetAdded($0.drafts).isEmpty }
    }

    /// "All remaining payments (4)": the number counts only what is not added yet.
    func label(for choice: CalendarChoice) -> String {
        guard choice.drafts.count > 1 else { return choice.title }
        return "\(choice.title) (\(log.notYetAdded(choice.drafts).count))"
    }

    func add(_ choice: CalendarChoice, toasts: ToastCenter) async {
        let pending = log.notYetAdded(choice.drafts)
        guard !pending.isEmpty else {
            toasts.show("Already in your Calendar", tone: .info)
            return
        }
        isAdding = true
        let outcome = await service.add(pending)
        isAdding = false
        switch outcome {
        case .added:
            log.remember(pending)
            changes += 1
            toasts.show(pending.count == 1 ? "Added to Calendar"
                                           : "Added \(pending.count) payments to Calendar")
        case .denied:
            toasts.show("Allow Calendar access for Benah in Settings", tone: .danger)
        case .failed:
            toasts.show("Couldn't add it. Please try again.", tone: .danger)
        }
    }
}
