// LammahPickNewDatesView.swift
// Figma: PickNewDates-NewVote (_GhufranShehab_202406259)
// Task: L5 · The host starts a new date vote
//
// Opened as a sheet from the vote results when none of the days is good enough. The host taps
// the new days (a week at a time with the boxes on the left), keeps the day people liked most
// last time if they want, and starts a new vote. Old votes are cleared and everyone votes again.
// Present it inside a NavigationStack (LammahDateVoteView does).

import SwiftUI

struct LammahPickNewDatesView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var picked: Set<Date> = []
    @State private var month: Date = BenahTime.today
    @State private var keepLastFavourite = true
    @State private var isSaving = false

    private var names: MemberNames { MemberNames.shared }

    /// The day with the most votes in the vote that is being replaced.
    private var carried: DateVoteOption? {
        guard let top = lammah.dateVoteOptions.first, top.votes > 0 else { return nil }
        return top
    }

    /// Every day that goes into the new vote.
    private var allDays: Set<Date> {
        var days = picked
        if keepLastFavourite, let carried { days.insert(carried.day) }
        return days
    }

    private func isFuture(_ day: Date) -> Bool { day >= BenahTime.today }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Pick new dates")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Tap the new days to add. Everyone votes again, and the old votes are cleared.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }

                LammahCalendar(month: $month, showsWeekBoxes: true,
                               isEnabled: isFuture,
                               isSelected: { picked.contains($0) },
                               onTap: { day in
                                   if picked.contains(day) { picked.remove(day) } else { picked.insert(day) }
                               },
                               onToggleWeek: { days, on in
                                   for day in days {
                                       if on { picked.insert(day) } else { picked.remove(day) }
                                   }
                               })

                if !picked.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(picked.count) new \(picked.count == 1 ? "day" : "days")")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                        Text(CreateLammahFlow.daysText(picked))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.s16)
                    .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(Color.benah.borderDefault, lineWidth: 1)
                    }
                    .accessibilityElement(children: .combine)
                }

                if let carried { carriedCard(carried) }

                if allDays.count < 2 {
                    Text("Pick at least two days so there is something to vote on.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                } else if allDays.count > 10 {
                    Text("Pick 10 days or fewer.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.danger)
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
                    Task { await start() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Start new vote") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(allDays.count < 2 || allDays.count > 10 || isSaving)
            }
        }
        .task { await names.load(lammah.participantIds, from: session.store) }
    }

    /// "Also in the new vote · most picked last time": Sat 28 Nov · Isha · 6 of 8.
    private func carriedCard(_ option: DateVoteOption) -> some View {
        let shared = lammah.sharedParts(on: option.day)
        let parts = shared.isEmpty ? lammah.offeredParts(on: option.day) : shared
        return VStack(alignment: .leading, spacing: Space.s12) {
            Toggle(isOn: $keepLastFavourite) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also in the new vote · most picked last time")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    Text("\(option.day.lammahShortDay)\(parts.isTimeSet ? " · \(parts.summary)" : "") · \(option.votes) of \(lammah.votingMemberIds.count)")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                        .multilineTextAlignment(.leading)
                }
            }
            .toggleStyle(.benah)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    private func start() async {
        guard let me = session.currentUser else { return }
        let days = allDays.sorted()
        let times: [DayTimes] = days.map { day in
            if let carried, carried.day == day {
                let shared = lammah.sharedParts(on: day)
                return DayTimes(day: day, parts: shared.isEmpty ? lammah.offeredParts(on: day) : shared)
            }
            return DayTimes(day: day, parts: DayPart.allCases)
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).startDateVote(lammah.id, options: days, times: times)
            toasts.show("The new vote is open. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
