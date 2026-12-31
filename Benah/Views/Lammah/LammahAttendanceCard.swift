// LammahAttendanceCard.swift
// Task: L8 · Who is coming (host only)
//
// Part of the host's plan page (LammahPlanView): who is bringing children and who hasn't
// answered, with "Change my answer" on the host's own row and a reminder for those still to answer.
// Members never see this card.

import SwiftUI

struct LammahAttendanceCard: View {
    let lammah: Lammah
    /// Shows "Change my answer" on my row. nil = nothing to change right now.
    var onChangeMine: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showReminder = false
    @State private var isMovingOn = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var waitingOthers: [String] { lammah.waitingForAttendance.filter { $0 != myId } }

    var body: some View {
        let members = lammah.memberIds
        let answered = members.filter { lammah.attendance?[$0] != nil }.count
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Who's coming").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    // Plain text, not a grey badge.
                    Text("\(answered) of \(members.count) answered")
                        .benahFont(.captionStrong)
                        .foregroundStyle(answered == members.count ? Color.benah.success : Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
                if !waitingOthers.isEmpty {
                    LammahMoveOnButton(waiting: waitingOthers, action: "answered about children",
                                       outcome: "They'll count as bringing none unless they answer later. "
                                           + (lammah.hasCosts ? "Everything will be confirmed and everyone will see their share of the costs."
                                                              : "Everything will be confirmed and everyone will be told."),
                                       isBusy: isMovingOn) { await moveOn() }
                }
            }
            HStack(spacing: 0) {
                stat("\(lammah.attendingIds.count)", "Adults")
                stat("\(lammah.childrenComing)", "Children")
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
            LammahReminderSheet(people: waitingOthers, action: "answered about children") {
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

    /// Confirms everything with the answers that are in.
    private func moveOn() async {
        guard let me = session.currentUser else { return }
        isMovingOn = true
        defer { isMovingOn = false }
        do {
            try await LammahService(store: session.store, me: me).confirmEverything(lammah.id, withoutWaiting: true)
            toasts.show("Everything is confirmed. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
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
                if lammah.attendance?[id] != nil { StatusBadge("Answered", tone: .success) }
            }
            .accessibilityElement(children: .combine)
            // My own answer is changed where it is shown, lined up with my name.
            if id == myId, let onChangeMine {
                Button { onChangeMine() } label: {
                    HStack(spacing: Space.s4) {
                        BenahIconView(.edit, size: 14)
                        Text("Change my answer").benahFont(.labelM)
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

    /// "No children", "2 children", or nil before they answer.
    private func personDetail(_ id: String) -> String? {
        guard lammah.attendance?[id] != nil else { return nil }
        let kids = lammah.childrenCount[id] ?? 0
        return kids == 0 ? "No children" : "\(kids) \(kids == 1 ? "child" : "children")"
    }
}
