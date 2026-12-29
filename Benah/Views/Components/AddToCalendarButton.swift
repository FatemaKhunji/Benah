// AddToCalendarButton.swift
//
// Purpose: one small shared icon button for the top bar of a screen: "Add to Calendar".
// With one choice, a tap adds it. With several choices (Jam'iya: this payment or all
// the remaining ones), a tap opens a small menu. The result shows as a toast.
// Events already added are remembered (CalendarAddedLog), so nothing is added twice.
//
// 📘 Learning note: @State remembers things for as long as the button is on screen.
// `changes` is bumped after an add, which makes SwiftUI redraw the icon.

import SwiftUI

struct AddToCalendarButton: View {
    let choices: [CalendarChoice]
    /// A round shortcut with its name below (inside a Jam'iya), instead of only an icon.
    var isShortcut = false

    @State private var isAdding = false
    @State private var changes = 0
    @State private var service = CalendarService()
    @Environment(ToastCenter.self) private var toasts

    private let log = CalendarAddedLog()

    init(choices: [CalendarChoice], isShortcut: Bool = false) {
        self.choices = choices
        self.isShortcut = isShortcut
    }

    init(draft: CalendarEventDraft) {
        self.choices = [.single(draft)]
    }

    /// Everything the biggest choice would add is already in the Calendar.
    private var everythingAdded: Bool {
        guard let biggest = choices.max(by: { $0.drafts.count < $1.drafts.count }) else { return false }
        return log.notYetAdded(biggest.drafts).isEmpty
    }

    var body: some View {
        let _ = changes
        Group {
            if choices.count > 1 {
                Menu {
                    if visibleChoices.isEmpty {
                        Button("Everything is already added") {}
                            .disabled(true)
                    } else {
                        ForEach(visibleChoices) { choice in
                            Button(label(for: choice)) { Task { await add(choice) } }
                        }
                    }
                } label: {
                    icon
                }
            } else if let only = choices.first {
                Button {
                    Task { await add(only) }
                } label: {
                    icon
                }
            }
        }
        .disabled(isAdding || everythingAdded)
        .accessibilityLabel(everythingAdded ? "Added to Calendar" : "Add to Calendar")
        .accessibilityHint("Adds this date to your Calendar with reminders")
    }

    /// Choices that still have something to add.
    private var visibleChoices: [CalendarChoice] {
        choices.filter { !log.notYetAdded($0.drafts).isEmpty }
    }

    /// "All remaining payments (4)": the number counts only what is not added yet.
    private func label(for choice: CalendarChoice) -> String {
        guard choice.drafts.count > 1 else { return choice.title }
        return "\(choice.title) (\(log.notYetAdded(choice.drafts).count))"
    }

    @ViewBuilder private var icon: some View {
        let _ = changes
        if isShortcut {
            JamiyaShortcutLabel(title: "Calendar", systemImage: everythingAdded ? "calendar.badge.checkmark" : "calendar")
        } else {
            Image(systemName: everythingAdded ? "calendar.badge.checkmark" : "calendar.badge.plus")
        }
    }

    private func add(_ choice: CalendarChoice) async {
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
