// LammahAddDatesView.swift
// Task: L5 · Add free days
//
// Host only: offers more days on top of the ones already there. Nothing already offered or
// answered is changed, and members are told that there are new days to look at.

import SwiftUI

struct LammahAddDatesView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Editing: Identifiable {
        let day: Date
        var id: Date { day }
    }

    /// Most days that can be added in one go.
    private let limit = 10

    @State private var picked: [Date: [DayPart]] = [:]
    @State private var month: Date = BenahTime.today
    @State private var editing: Editing?
    @State private var isSaving = false

    private var offered: Set<Date> { Set(lammah.candidateDates.map(BenahTime.startOfDay)) }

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
                        Text("These are added to the days you already offered. Everyone is told.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    LammahCalendar(month: $month,
                                   isEnabled: { $0 >= BenahTime.today && !offered.contains(BenahTime.startOfDay($0)) },
                                   isSelected: { picked[$0] != nil },
                                   onTap: { toggle($0) },
                                   selectedLegend: "New days",
                                   availableLegend: "Can be added")
                    Text("Already offered: \(lammah.candidateDates.sorted().map(\.lammahShortDay).joined(separator: ", "))")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    if !picked.isEmpty {
                        DayTimesList(items: pickedList) { editing = Editing(day: $0.day) }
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
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Add these days") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(picked.isEmpty || isSaving)
                }
            }
            .sheet(item: $editing) { item in
                DayTimesSheet(day: item.day,
                              initial: picked[item.day] ?? [],
                              onSave: { picked[item.day] = $0 },
                              onRemove: { picked[item.day] = nil })
            }
        }
        .toastHost()
    }

    private func toggle(_ day: Date) {
        if picked[day] != nil {
            picked[day] = nil
        } else if picked.count < limit {
            picked[day] = DayPart.allCases
        } else {
            toasts.show("Add up to \(limit) days at a time.", tone: .info, reduceMotion: reduceMotion)
        }
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).addDates(lammah.id, days: pickedList)
            toasts.show("Days added. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
