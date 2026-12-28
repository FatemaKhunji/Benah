// LammahAttendanceCard.swift
// Task: L8 · Who is coming (host only)
//
// Part of the host's plan page (LammahPlanView): who has said they are coming and who hasn't,
// with "Change my attendance" on the host's own row and a reminder for those still to answer.
// Members never see this card.

import SwiftUI

struct LammahAttendanceCard: View {
    let lammah: Lammah
    /// Shows "Change my attendance" on my row. nil = nothing to change right now.
    var onChangeMine: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showReminder = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var waitingOthers: [String] { lammah.waitingForAttendance.filter { $0 != myId } }

    var body: some View {
        let members = lammah.memberIds
        let answered = members.filter { lammah.attendance?[$0] != nil }.count
        let notGoing = members.filter { lammah.attendance?[$0] == false }.count
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Who's coming").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Plain text, not a grey badge.
                Text("\(answered) of \(members.count) answered")
                    .benahFont(.captionStrong)
                    .foregroundStyle(answered == members.count ? Color.benah.success : Color.benah.textSecondary)
            }
            HStack(spacing: 0) {
                stat("\(lammah.attendingIds.count)", "Adults going")
                stat("\(lammah.childrenComing)", "Children")
                stat("\(notGoing)", "Not going")
            }
            Divider()
            ForEach(members, id: \.self) { id in personRow(id) }
            if !waitingOthers.isEmpty {
                Button("Send a reminder") { showReminder = true }
                    .buttonStyle(.benah(.secondary))
            }
        }
        .benahCard()
        .sheet(isPresented: $showReminder) {
            LammahReminderSheet(people: waitingOthers, action: "said if they're coming") {
                await sendReminder()
            }
        }
    }

    /// Sends the reminder after the host taps Send in the pop-up. Returns true when it went out.
    private func sendReminder() async -> Bool {
        guard let me = session.currentUser else { return false }
        do {
            let count = try await LammahService(store: session.store, me: me).remindAttendance(lammah.id)
            toasts.show("Reminder sent to \(count) \(count == 1 ? "person" : "people").",
                        tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).benahFont(.amountM).foregroundStyle(Color.benah.textPrimary)
            Text(label).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Someone who hasn't answered yet shows just their name.
    private func personRow(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s12) {
                AvatarView(initials: names.name(id).initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(names.display(id, me: myId))
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    if let detail = personDetail(id) {
                        Text(detail)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
                Spacer(minLength: Space.s8)
                switch lammah.attendance?[id] {
                case .some(true): StatusBadge("Confirmed", tone: .success)
                case .some(false): StatusBadge("Not going", tone: .danger)
                case .none: EmptyView()
                }
            }
            .accessibilityElement(children: .combine)
            // My own answer is changed where it is shown, lined up with my name.
            if id == myId, let onChangeMine {
                Button { onChangeMine() } label: {
                    HStack(spacing: Space.s4) {
                        BenahIconView(.edit, size: 14)
                        Text("Change my attendance").benahFont(.labelM)
                    }
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 52)
            }
        }
    }

    /// "1 adult + 2 children", "1 adult", "Can't make it", or nil before they answer.
    private func personDetail(_ id: String) -> String? {
        switch lammah.attendance?[id] {
        case .some(true):
            let kids = lammah.childrenCount[id] ?? 0
            return kids == 0 ? "1 adult" : "1 adult + \(kids) \(kids == 1 ? "child" : "children")"
        case .some(false): return "Can't make it"
        case .none: return nil
        }
    }
}
