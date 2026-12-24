// LammahEditDatesView.swift
// Task: L5 · Change the dates
//
// Host only, in two steps: add or remove the offered days, then say which of them you are
// free on (your earlier picks are already there). Everyone else is then asked to do the same.

import SwiftUI

struct LammahEditDatesView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step { case dates, mine }
    private struct Editing: Identifiable {
        let day: Date
        var id: Date { day }
    }

    @State private var step: Step = .dates
    @State private var offered: [Date: [DayPart]] = [:]
    /// What was offered when the page opened, to tell whether anything changed.
    @State private var original: [Date: [DayPart]] = [:]
    @State private var mine: [Date: [DayPart]] = [:]
    @State private var noneWork = false
    @State private var month: Date = BenahTime.today
    @State private var editing: Editing?
    @State private var isSaving = false
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    if step == .dates { datesStep } else { mineStep }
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
                    Button {
                        if step == .mine { step = .dates } else { dismiss() }
                    } label: {
                        BenahIconView(step == .mine ? .back : .close, size: 18)
                    }
                    .accessibilityLabel(step == .mine ? "Back" : "Close")
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .sheet(item: $editing) { item in
                DayTimesSheet(day: item.day,
                              initial: (step == .dates ? offered : mine)[item.day] ?? [],
                              allowed: step == .dates ? DayPart.allCases : (offered[item.day] ?? DayPart.allCases),
                              onSave: { parts in
                                  if step == .dates { offered[item.day] = parts } else { mine[item.day] = parts }
                              },
                              onRemove: {
                                  if step == .dates { offered[item.day] = nil } else { mine[item.day] = nil }
                              })
            }
        }
        .toastHost()
        .onAppear(perform: load)
    }

    private var datesStep: some View {
        Group {
            heading("Change the dates", "Tap a day to add it or remove it.")
            LammahCalendar(month: $month, showsWeekBoxes: true,
                           isEnabled: { $0 >= BenahTime.today },
                           isSelected: { offered[$0] != nil },
                           onTap: { day in offered[day] = offered[day] == nil ? DayPart.allCases : nil },
                           onToggleWeek: { days, on in
                               for day in days { offered[day] = on ? (offered[day] ?? DayPart.allCases) : nil }
                           })
            if !offered.isEmpty {
                DayTimesList(items: list(offered)) { editing = Editing(day: $0.day) }
            }
        }
    }

    private var mineStep: some View {
        Group {
            heading("When are you free?", "Your earlier picks are selected.")
            LammahCalendar(month: $month,
                           isEnabled: { offered[$0] != nil },
                           isSelected: { !noneWork && mine[$0] != nil },
                           onTap: { day in
                               if noneWork { noneWork = false; mine = [:] }
                               mine[day] = mine[day] == nil ? offered[day] : nil
                           },
                           selectedLegend: "Your availability",
                           availableLegend: "Offered days")
            LammahNoneWorkBox(isOn: $noneWork)
            if !noneWork && !mine.isEmpty {
                DayTimesList(items: list(mine), canEdit: { (offered[$0.day]?.count ?? 0) > 1 }) {
                    editing = Editing(day: $0.day)
                }
            }
        }
    }

    private var bottomBar: some View {
        BottomActionBar {
            if step == .dates {
                Button("Next") { toMine() }
                    .buttonStyle(.benah(.primary))
                    .disabled(offered.isEmpty || offered == original)
            } else {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Save and ask everyone") }
                }
                .buttonStyle(.benah(.primary))
                .disabled((mine.isEmpty && !noneWork) || isSaving)
            }
        }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private func list(_ days: [Date: [DayPart]]) -> [DayTimes] {
        days.map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        for date in lammah.candidateDates {
            let day = BenahTime.startOfDay(date)
            if day >= BenahTime.today { offered[day] = lammah.offeredParts(on: day) }
        }
        original = offered
        for entry in lammah.availability[lammah.hostId] ?? [] {
            mine[BenahTime.startOfDay(entry.day)] = entry.parts.sorted()
        }
        noneWork = lammah.unavailable.contains(lammah.hostId)
        month = offered.keys.min() ?? BenahTime.today
    }

    /// Drops picks for days (or times) that are no longer offered.
    private func toMine() {
        mine = mine.reduce(into: [:]) { result, pick in
            let parts = pick.value.filter { (offered[pick.key] ?? []).contains($0) }
            if !parts.isEmpty { result[pick.key] = parts }
        }
        month = offered.keys.min() ?? month
        step = .mine
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me)
                .editDates(lammah.id, offered: list(offered), mine: noneWork ? [] : list(mine))
            toasts.show("Dates updated. Everyone has been asked again.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
