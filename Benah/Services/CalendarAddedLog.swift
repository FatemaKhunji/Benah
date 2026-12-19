// CalendarAddedLog.swift
//
// Purpose: remembers which events Benah already added to the Calendar, so tapping
// "Add to Calendar" twice (or adding "all remaining payments" after "this payment")
// never creates the same event twice.
//
// 📘 Learning note: UserDefaults is a tiny box on the phone where an app can keep
// small things between launches. We keep one short text per event: its title and its
// start time. Benah can only ADD to the Calendar (it can't read it), so this memory
// is the only way it knows what it added before.

import Foundation

struct CalendarAddedLog {
    private let defaults: UserDefaults
    private let storageKey = "calendar.addedEvents"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var keys: Set<String> {
        Set(defaults.stringArray(forKey: storageKey) ?? [])
    }

    /// The drafts that are not in the Calendar yet.
    func notYetAdded(_ drafts: [CalendarEventDraft]) -> [CalendarEventDraft] {
        let known = keys
        return drafts.filter { !known.contains($0.key) }
    }

    func remember(_ drafts: [CalendarEventDraft]) {
        defaults.set(Array(keys.union(drafts.map(\.key))), forKey: storageKey)
    }
}
