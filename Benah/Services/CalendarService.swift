// CalendarService.swift
//
// Purpose: saves a CalendarEventDraft into the phone's Calendar app (EventKit),
// with a reminder. It asks for permission the first time.
//
// 📘 Learning note: "write-only" access.
// Benah only needs to ADD events, never to read the person's calendar. iOS has a
// special permission for that ("add events only"), which is more private than full
// access, so people are more likely to say yes.

import EventKit

@MainActor
final class CalendarService {
    enum Outcome {
        case added
        case denied
        case failed
    }

    private let store = EKEventStore()

    func add(_ drafts: [CalendarEventDraft]) async -> Outcome {
        do {
            guard try await store.requestWriteOnlyAccessToEvents() else { return .denied }
            guard let calendar = store.defaultCalendarForNewEvents else { return .failed }

            for draft in drafts {
                let event = EKEvent(eventStore: store)
                event.title = draft.title
                event.notes = draft.notes
                event.isAllDay = draft.isAllDay
                event.startDate = draft.start
                event.endDate = draft.end
                event.calendar = calendar
                for offset in draft.reminderOffsets {
                    event.addAlarm(EKAlarm(relativeOffset: offset))
                }
                try store.save(event, span: .thisEvent)
            }
            return .added
        } catch {
            return .failed
        }
    }
}
