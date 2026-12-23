// LammahAttendanceStatusView.swift
// Task: L8 · Who is coming (host only)
//
// Opened when the host taps "Confirm my attendance" on the plan page. It shows who has said
// they are coming and who hasn't, and is where the host confirms everything once all members
// have answered. Members never see this page: they only answer for themselves.
//
//   "Confirm everything"      the plan is fully confirmed: attendance is fixed and everyone
//                             sees their share of the costs (LammahService.confirmEverything)
//   "Change my attendance"    on the host's own row: back to the plan page to change it
//   "Create a Qattah"         after confirming everything, when the Lammah costs money
//
// The Lammah is not "completed" here: it only counts as completed after its date and time.

import SwiftUI

struct LammahAttendanceStatusView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Newest copy, so answers appear while this page is open.
    @State private var live: Lammah?
    @State private var busy = false
    @State private var confirmAll = false

    private var current: Lammah { live ?? lammah }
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

                if current.isFinalised {
                    LammahPlanBanner(title: "Everything is confirmed",
                                     message: "Attendance is fixed and everyone can see their share.", tone: .success)
                }
                attendanceCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(current.title)
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            if canChange {
                bottomBar
            } else if current.isFinalised && current.hasCosts && current.isHost(myId) {
                BottomActionBar { LammahQattahButton(lammah: current) }
            }
        }
        .alert("Confirm everything for \(current.title)?", isPresented: $confirmAll) {
            Button("Confirm everything") { Task { await confirmEverything() } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text(current.hasCosts
                 ? "Attendance will be fixed and everyone will see their share of the costs."
                 : "Attendance will be fixed and everyone will be told it's all set.")
        }
        .task { await listen() }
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
                Button { dismiss() } label: {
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

    private func listen() async {
        guard let me = session.currentUser else { return }
        do {
            for try await latest in LammahService(store: session.store, me: me).watch(lammah.id) {
                if let latest { live = latest }
            }
        } catch {
            print("⚠️ Lammah attendance: \(error)")
        }
    }
}
