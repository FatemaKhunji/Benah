// LammahAddDatesView.swift
// Task: L5 · Edit free days
//
// Host only: the offered days show as selected, with how many members picked each. Tapping adds
// or removes a day; removing one that anyone picked (me included) asks first. Other answers are kept.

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

    private struct PickedDay: Identifiable {
        let day: Date
        var id: Date { day }
    }

    private struct Removal {
        let day: Date
        let pickers: [String]
    }

    /// Most days that can be added in one go.
    private let limit = 10

    /// New days, with their times.
    @State private var picked: [Date: [DayPart]] = [:]
    /// Offered days I'm taking off.
    @State private var removed: Set<Date> = []
    /// A picked day, waiting for me to confirm.
    @State private var removal: Removal?
    /// The day whose list of members is open.
    @State private var listDay: PickedDay?
    @State private var month: Date = BenahTime.today
    @State private var editing: Editing?
    @State private var isSaving = false

    private var offered: Set<Date> { Set(lammah.candidateDates.map(BenahTime.startOfDay)) }

    private var names: MemberNames { MemberNames.shared }
    private var hasChanges: Bool { !picked.isEmpty || !removed.isEmpty }
    /// Something is still on offer after these changes.
    private var keepsADay: Bool {
        !picked.isEmpty || offered.subtracting(removed).contains { $0 >= BenahTime.today }
    }

    /// Who picked this day, for the counts and the list. The host is included, except in
    /// Place first.
    private func pickers(on day: Date) -> [String] {
        lammah.countedPickers(on: day)
    }

    /// Offered days that stay and that someone picked.
    private var pickedByMembers: [Date] {
        offered.subtracting(removed).filter { $0 >= BenahTime.today && !pickers(on: $0).isEmpty }.sorted()
    }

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
                        Text("Tap a day to add or remove it.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    LammahCalendar(style: .compact,
                                   month: $month,
                                   // Today can't be added. If it's already offered it can still be taken off.
                                   isEnabled: { $0 > BenahTime.today || ($0 == BenahTime.today && isOffered($0)) },
                                   isSelected: { isOffered($0) },
                                   onTap: { toggle($0) },
                                   selectedLegend: "Offered days",
                                   availableLegend: "Can be added",
                                   pickCount: { pickers(on: $0).count })
                    Text("The small number is how many members picked that day.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    if !pickedByMembers.isEmpty { membersCard }
                    if !keepsADay {
                        Text("Keep at least one day.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    if !picked.isEmpty {
                        Text("Times for new days")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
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
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Save changes") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(!hasChanges || !keepsADay || isSaving)
                }
            }
            .sheet(item: $editing) { item in
                DayTimesSheet(day: item.day,
                              initial: picked[item.day] ?? [],
                              onSave: { picked[item.day] = $0 },
                              onRemove: { picked[item.day] = nil })
            }
            .alert("Remove \(removal?.day.lammahShortDay ?? "this day")?",
                   isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                   presenting: removal) { item in
                Button("Remove", role: .destructive) { removed.insert(item.day) }
                Button("Keep it", role: .cancel) {}
            } message: { item in
                Text(removalMessage(item.pickers))
            }
            .task { await names.load(lammah.participantIds, from: session.store) }
        }
        .toastHost()
    }

    /// Who loses the day if I remove it.
    private func removalMessage(_ pickers: [String]) -> String {
        let others = pickers.filter { $0 != lammah.hostId }
        if others.isEmpty { return "You picked this day. It will be removed from your free days." }
        let who = names.list(others, firstNamesOnly: true)
        if others.count == pickers.count { return "\(who) picked this day. It will be removed from their free days." }
        return "You and \(who) picked this day. It will be removed from your free days and theirs."
    }

    private var membersCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Picked by members")
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(pickedByMembers, id: \.self) { day in
                let count = pickers(on: day).count
                HStack(spacing: Space.s12) {
                    LammahDayTile(day: day, isMine: lammah.availableMembers(on: day).contains(lammah.hostId))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.lammahShortDay)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text("\(count) picked")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: Space.s8)
                    Button("See who") { listDay = PickedDay(day: day) }
                        .buttonStyle(.benah(.secondary, size: .small))
                        .fixedSize()
                        .accessibilityLabel("See who picked \(day.lammahShortDay)")
                }
                .frame(minHeight: 44)
            }
        }
        .benahCard()
        .sheet(item: $listDay) { item in pickersList(item.day) }
    }

    private func pickersList(_ day: Date) -> some View {
        let people = pickers(on: day)
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(people, id: \.self) { id in
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: names.name(id).initials)
                            Text(names.display(id, me: session.currentUser?.id))
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, Space.s8)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, Space.s20)
            }
            .benahScreenBackground()
            .navigationTitle("\(people.count) picked · \(day.lammahShortDay)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { listDay = nil } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func isOffered(_ day: Date) -> Bool {
        picked[day] != nil || (offered.contains(day) && !removed.contains(day))
    }

    private func toggle(_ day: Date) {
        if offered.contains(day) {
            if removed.contains(day) {
                removed.remove(day)
            } else if lammah.availableMembers(on: day).isEmpty {
                removed.insert(day)
            } else {
                // Anyone's pick counts, mine too.
                removal = Removal(day: day, pickers: lammah.availableMembers(on: day))
            }
        } else if picked[day] != nil {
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
            try await LammahService(store: session.store, me: me).updateDays(lammah.id, adding: pickedList,
                                                                                 removing: Array(removed))
            toasts.show("Free days saved.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
