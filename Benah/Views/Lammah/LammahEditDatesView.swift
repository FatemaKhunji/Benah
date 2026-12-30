// LammahEditDatesView.swift
// Task: L5 · Change the dates
//
// Host only, one page: the days in the vote are already selected. Add or remove days (removing
// one that was in the vote is confirmed first), then the vote starts again straight away.

import SwiftUI

struct LammahEditDatesView: View {
    let lammah: Lammah
    /// Choosing new dates: nothing is picked to begin with.
    var startsEmpty = false

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Editing: Identifiable {
        let day: Date
        var id: Date { day }
    }

    @State private var picked: [Date: [DayPart]] = [:]
    /// The days that were in the vote when the page opened.
    @State private var original: [Date: [DayPart]] = [:]
    @State private var month: Date = BenahTime.today
    @State private var editing: Editing?
    /// A day from the vote the host wants to remove, waiting for "Remove" or "Keep".
    @State private var dayToRemove: Date?
    /// Set by the times sheet's "Remove day": asked about once the sheet has closed.
    @State private var removeAfterSheet: Date?
    @State private var isSaving = false
    @State private var didLoad = false
    /// Days offered before that weren't part of the tie: picking one again is confirmed first.
    @State private var dropped: [Date: [DayPart]] = [:]
    @State private var dayToAddBack: Date?

    private var isCollecting: Bool { lammah.stage == .collectingAvailability }
    private var minimumDays: Int { isCollecting ? 1 : 2 }
    private var nextStep: String { isCollecting ? "picks their free days again" : "votes again" }

    private var pickedList: [DayTimes] {
        picked.map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text("Edit free days")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text(lammah.approach == .placeFirst
                             ? "Add or remove days the place is free, then everyone \(nextStep)."
                             : "Add or remove days, then everyone \(nextStep).")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    LammahCalendar(month: $month,
                                   isEnabled: { $0 > BenahTime.today || ($0 == BenahTime.today && picked[$0] != nil) },
                                   isSelected: { picked[$0] != nil },
                                   onTap: { toggle($0) })
                    if !picked.isEmpty {
                        DayTimesList(items: pickedList) { editing = Editing(day: $0.day) }
                    }
                    if picked.count < minimumDays {
                        hint(isCollecting ? "Pick at least one day."
                             : "Keep at least two days so there is something to vote on.")
                    } else if picked.count > 10 {
                        hint("Pick 10 days or fewer.")
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .benahScreenBackground()
            .navigationTitle(lammah.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text(isCollecting ? "Save the new dates" : "Open a vote") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(picked == original || !(minimumDays...10).contains(picked.count) || isSaving)
                }
            }
            .sheet(item: $editing, onDismiss: {
                if let day = removeAfterSheet { remove(day) }
                removeAfterSheet = nil
            }) { item in
                DayTimesSheet(day: item.day,
                              initial: picked[item.day] ?? [],
                              onSave: { picked[item.day] = $0 },
                              onRemove: { removeAfterSheet = item.day })
            }
            .alert("Remove \(dayToRemove?.lammahShortDay ?? "this day") from the vote?",
                   isPresented: Binding(get: { dayToRemove != nil }, set: { if !$0 { dayToRemove = nil } })) {
                Button("Remove", role: .destructive) {
                    if let day = dayToRemove { picked[day] = nil }
                    dayToRemove = nil
                }
                Button("Keep it", role: .cancel) { dayToRemove = nil }
            } message: {
                Text("Nobody will be able to vote for it.")
            }
            .alert("Select \(dayToAddBack?.lammahShortDay ?? "this day") again?",
                   isPresented: Binding(get: { dayToAddBack != nil }, set: { if !$0 { dayToAddBack = nil } })) {
                Button("Select it") {
                    if let day = dayToAddBack { picked[day] = dropped[day] }
                    dayToAddBack = nil
                }
                Button("Cancel", role: .cancel) { dayToAddBack = nil }
            } message: {
                Text("It wasn't one of the tied dates. Are you sure you want to select it again?")
            }
        }
        .toastHost()
        .onAppear { load() }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .benahFont(.caption)
            .foregroundStyle(Color.benah.textSecondary)
    }

    private func toggle(_ day: Date) {
        if picked[day] != nil {
            remove(day)
        } else if original[day] == nil, dropped[day] != nil {
            dayToAddBack = day
        } else {
            // A day that was in the vote comes back with its time.
            picked[day] = original[day] ?? DayPart.allCases
        }
    }

    /// A day from the vote is confirmed first; one just added goes straight away.
    private func remove(_ day: Date) {
        if original[day] != nil { dayToRemove = day } else { picked[day] = nil }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if startsEmpty { return }
        // In a vote these are the days being voted on. Before the first vote, the days that
        // would go into it.
        // After a tie, only the tied days start selected.
        let tied = lammah.tiedDates
        let inVote = !tied.isEmpty ? tied
            : lammah.stage == .dateVote || lammah.suggestedVoteDays.isEmpty
            ? lammah.candidateDates : lammah.suggestedVoteDays
        for date in inVote {
            let day = BenahTime.startOfDay(date)
            if day >= BenahTime.today { picked[day] = lammah.offeredParts(on: day) }
        }
        original = picked
        if !tied.isEmpty {
            for date in lammah.allAskedDates {
                let day = BenahTime.startOfDay(date)
                if day >= BenahTime.today && picked[day] == nil { dropped[day] = lammah.offeredParts(on: day) }
            }
        }
        month = picked.keys.min() ?? BenahTime.today
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).editDates(lammah.id, days: pickedList)
            toasts.show(isCollecting ? "Dates saved. Everyone has been asked to pick again."
                        : "The new vote is open. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
