// LammahAttendanceStatusView.swift
// Task: L8 · Who is coming (host only)
//
// Shown in place of the plan page when the host taps "Confirm my attendance", so the back arrow
// goes to the list. It shows who has said
// they are coming and who hasn't, and is where the host confirms everything once all members
// have answered. Members never see this page: they only answer for themselves.
//
//   "Confirm everything"      the plan is fully confirmed: attendance is fixed and everyone
//                             sees their share of the costs (LammahService.confirmEverything);
//                             the fully confirmed page then opens by itself
//   "Change my attendance"    on the host's own row: back to the plan page to change it
//
// The Lammah is not "completed" here: it only counts as completed after its date and time.

import SwiftUI

struct LammahAttendanceStatusView: View {
    let lammah: Lammah
    /// Back to the plan page, where my answer is changed.
    let onChangeAttendance: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var busy = false
    @State private var confirmAll = false

    /// Kept up to date by LammahDetailView, which listens live.
    private var current: Lammah { lammah }
    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var canChange: Bool { !current.isFinalised && !current.isOver }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Who's coming")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s8)

                attendanceCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(current.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if canChange { bottomBar }
        }
        .alert("Confirm everything for \(current.title)?", isPresented: $confirmAll) {
            Button("Confirm everything") { Task { await confirmEverything() } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text(current.hasCosts
                 ? "Attendance will be fixed and everyone will see their share of the costs."
                 : "Attendance will be fixed and everyone will be told it's all set.")
        }
    }

    // MARK: - Who answered

    private var attendanceCard: some View {
        let members = current.memberIds
        let answered = members.filter { current.attendance?[$0] != nil }.count
        let notGoing = members.filter { current.attendance?[$0] == false }.count
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Attendance").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                // Plain text, not a grey badge.
                Text("\(answered) of \(members.count) answered")
                    .benahFont(.captionStrong)
                    .foregroundStyle(answered == members.count ? Color.benah.success : Color.benah.textSecondary)
            }
            HStack(spacing: 0) {
                stat("\(current.attendingIds.count)", "Adults going")
                stat("\(current.childrenComing)", "Children")
                stat("\(notGoing)", "Not going")
            }
            Divider()
            ForEach(members, id: \.self) { id in personRow(id) }
        }
        .benahCard()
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
                switch current.attendance?[id] {
                case .some(true): StatusBadge("Confirmed", tone: .success)
                case .some(false): StatusBadge("Not going", tone: .danger)
                case .none: EmptyView()
                }
            }
            .accessibilityElement(children: .combine)
            // My own answer is changed where it is shown, lined up with my name.
            if id == myId && canChange {
                Button { onChangeAttendance() } label: {
                    HStack(spacing: Space.s4) {
                        BenahIconView(.edit, size: 14)
                        Text("Change my attendance").benahFont(.labelM)
                    }
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .padding(.leading, 52)
            }
        }
    }

    /// "1 adult + 2 children", "1 adult", "Can't make it", or nil before they answer.
    private func personDetail(_ id: String) -> String? {
        switch current.attendance?[id] {
        case .some(true):
            let kids = current.childrenCount[id] ?? 0
            return kids == 0 ? "1 adult" : "1 adult + \(kids) \(kids == 1 ? "child" : "children")"
        case .some(false): return "Can't make it"
        case .none: return nil
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        BottomActionBar {
            Button {
                confirmAll = true
            } label: {
                if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Confirm everything") }
            }
            .buttonStyle(.benah(.primary))
            // Only once every member has said if they are coming.
            .disabled(busy || !current.everyoneAnsweredAttendance)
        }
    }

    // MARK: - Data

    private func confirmEverything() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).confirmEverything(lammah.id)
            toasts.show("Everything is confirmed. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
