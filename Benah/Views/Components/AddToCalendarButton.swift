// AddToCalendarButton.swift
//
// Purpose: one small shared button, "Add to Calendar", for anywhere an action has a
// date (a Jam'iya payment, a Lammah gathering). One tap saves the event with a
// reminder. It shows what happened: adding, added, or why it couldn't.
//
// 📘 Learning note: @State remembers things for as long as the button is on screen.
// Here it remembers which "phase" the button is in, and SwiftUI redraws the button
// every time the phase changes.

import SwiftUI

struct AddToCalendarButton: View {
    let draft: CalendarEventDraft

    private enum Phase { case idle, adding, added, denied, failed }

    @State private var phase: Phase = .idle
    @State private var service = CalendarService()

    var body: some View {
        VStack(spacing: Space.s4) {
            Button {
                Task { await add() }
            } label: {
                HStack(spacing: Space.s8) {
                    BenahIconView(phase == .added ? .check : .calendar, size: 16)
                    Text(title)
                }
            }
            .buttonStyle(.benah(.secondary, size: .small))
            .disabled(phase == .adding || phase == .added)
            .accessibilityHint("Adds this date to your Calendar with a reminder")

            if let message {
                Text(message)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private var title: String {
        switch phase {
        case .adding: "Adding…"
        case .added: "Added to Calendar"
        default: "Add to Calendar"
        }
    }

    private var message: String? {
        switch phase {
        case .denied: "Allow Calendar access for Benah in Settings to add this."
        case .failed: "Couldn't add it. Please try again."
        default: nil
        }
    }

    private func add() async {
        phase = .adding
        switch await service.add(draft) {
        case .added: phase = .added
        case .denied: phase = .denied
        case .failed: phase = .failed
        }
    }
}

#Preview {
    AddToCalendarButton(draft: .lammahGathering(title: "Eid dinner", day: .now))
        .padding()
}
