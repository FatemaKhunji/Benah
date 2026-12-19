// LammahPlanView.swift
// Figma: ConfirmedPlan, LammahDetails-FamilyWinterCamp / -CousinsFarmNight / -NeighboursDinner,
//        PadelKarakNight-ConfirmedGuest, LammahHome-PlanConfirmed, LammahHome-PlaceFirst-Confirmed
//        (all _GhufranShehab_202406259)
// Task: L8 · The confirmed plan
//
// What a Lammah looks like once the date and place are fixed (and after it is completed):
// when and where, who is coming, the costs with my share, and the buttons for me.
//   Everyone: say if you're coming (LammahAttendanceView).
//   Host also: set up costs (LammahCostsSetupView) and mark the Lammah as completed.

import SwiftUI

struct LammahPlanView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var busy = false
    @State private var confirmComplete = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var isCompleted: Bool { lammah.stage == .completed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                whenAndWhere
                attendanceCard
                costsCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            if !isCompleted { bottomBar }
        }
        .alert("Mark \(lammah.title) as completed?", isPresented: $confirmComplete) {
            Button("Mark as completed") { Task { await complete() } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("Everyone will be told it's done.")
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(isHost ? "You organise" : "From \(names.name(lammah.hostId))")
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.lammah)
                Text(lammah.title)
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if !lammah.description.isEmpty {
                    Text(lammah.description)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: Space.s8)
            StatusBadge(lammah.stageText, tone: lammah.stageTone)
        }
    }

    private var whenAndWhere: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            if let day = lammah.confirmedDate {
                HStack(alignment: .top, spacing: Space.s12) {
                    LammahIconTile(icon: .calendar, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.lammahLongDay)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        if let parts = lammah.confirmedParts, !parts.isEmpty {
                            Text(parts.summary)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                AddToCalendarButton(draft: .lammahGathering(title: lammah.title, day: day, parts: lammah.confirmedParts))
            }
            if let venue = lammah.confirmedVenue {
                Divider()
                HStack(alignment: .top, spacing: Space.s12) {
                    LammahIconTile(icon: .pin, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        if !venue.area.isEmpty {
                            Text(venue.area)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        if !venue.notes.isEmpty {
                            Text(venue.notes)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                                .padding(.top, 2)
                        }
                        if let url = Self.mapURL(venue.mapLink) {
                            Link(destination: url) {
                                Text("Open in Maps")
                                    .benahFont(.labelM)
                                    .foregroundStyle(Color.benah.brandNavy)
                            }
                            .padding(.top, Space.s4)
                        }
                    }
                }
            }
        }
        .benahCard()
    }

    private var attendanceCard: some View {
        let members = lammah.memberIds
        let answered = members.filter { lammah.attendance?[$0] != nil }.count
        let notGoing = members.filter { lammah.attendance?[$0] == false }.count
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Attendance").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                StatusBadge("\(answered) of \(members.count) answered",
                            tone: answered == members.count ? .success : .neutral)
            }
            HStack(spacing: 0) {
                stat("\(lammah.attendingIds.count)", "Adults going")
                stat("\(lammah.childrenComing)", "Children")
                stat("\(notGoing)", "Not going")
            }

            if let myId, lammah.memberIds.contains(myId) {
                HStack {
                    Text("Your attendance").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    myAttendanceBadge(myId)
                }
            }

            Divider()
            Text("Everyone").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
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

    @ViewBuilder
    private func myAttendanceBadge(_ id: String) -> some View {
        switch lammah.attendance?[id] {
        case .some(true): StatusBadge("Going", tone: .success)
        case .some(false): StatusBadge("Not going", tone: .danger)
        case .none: StatusBadge("Not answered", tone: .warning)
        }
    }

    private func personRow(_ id: String) -> some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: names.name(id).initials)
            VStack(alignment: .leading, spacing: 2) {
                Text(names.display(id, me: myId))
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(personDetail(id))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            switch lammah.attendance?[id] {
            case .some(true): StatusBadge("Confirmed", tone: .success)
            case .some(false): StatusBadge("Not going", tone: .danger)
            case .none: StatusBadge("Waiting", tone: .neutral)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "1 adult + 2 children", "1 adult", or "Hasn't answered yet".
    private func personDetail(_ id: String) -> String {
        switch lammah.attendance?[id] {
        case .some(true):
            let kids = lammah.childrenCount[id] ?? 0
            return kids == 0 ? "1 adult" : "1 adult + \(kids) \(kids == 1 ? "child" : "children")"
        case .some(false): return "Can't make it"
        case .none: return "Hasn't answered yet"
        }
    }

    @ViewBuilder
    private var costsCard: some View {
        if lammah.hasCosts || isHost {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    Text("Costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    if lammah.linkedQattahId != nil { StatusBadge("Linked Qattah", tone: .qattah) }
                }

                if lammah.hasCosts {
                    if let venue = lammah.confirmedVenue, let cost = venue.cost {
                        costRow(venue.name, cost.price.formatted())
                        costRow("Split", cost.split == .weighted ? "Weighted · child = 0.5" : "Equal")
                    }
                    ForEach(lammah.optionalCosts) { item in
                        costRow(item.title, item.amount.formatted() + (item.isShared ? "" : " each"))
                    }
                    if let myId, let share = lammah.costShares()[myId] {
                        Divider()
                        costRow("Your share", share.formatted(), strong: true)
                    }
                } else {
                    Text("No costs yet. Add the place price or extras so everyone knows their share.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }

                if let qattahId = lammah.linkedQattahId {
                    NavigationLink {
                        QattahDetailView(qattahId: qattahId, title: "\(lammah.title) costs")
                    } label: {
                        linkLabel("Open Qattah")
                    }
                    .buttonStyle(.plain)
                }
                if isHost && !isCompleted {
                    NavigationLink {
                        LammahCostsSetupView(lammah: lammah)
                    } label: {
                        linkLabel(lammah.hasCosts ? "Edit costs" : "Set up costs")
                    }
                    .buttonStyle(.plain)
                }
            }
            .benahCard()
        }
    }

    private func costRow(_ title: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(title).benahFont(strong ? .bodyMStrong : .bodyM).foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s8)
            Text(value).benahFont(strong ? .bodyMStrong : .bodyM).foregroundStyle(Color.benah.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func linkLabel(_ text: String) -> some View {
        HStack {
            Text(text).benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
            Spacer()
            BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.brandNavy)
        }
        .padding(.top, Space.s4)
        .contentShape(Rectangle())
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if let myId, lammah.memberIds.contains(myId) {
            BottomActionBar {
                NavigationLink {
                    LammahAttendanceView(lammah: lammah)
                } label: {
                    Text(lammah.attendance?[myId] == nil ? "Confirm my attendance" : "Change my attendance")
                }
                .buttonStyle(.benah(.primary))
                if isHost {
                    Button("Mark as completed") { confirmComplete = true }
                        .buttonStyle(.benah(.secondary))
                        .disabled(busy)
                }
            }
        }
    }

    // MARK: - Actions

    private func complete() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).complete(lammah.id)
            toasts.show("\(lammah.title) is completed.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// "maps.app.goo.gl/abc" → https URL. Nil when empty or not a web address.
    private static func mapURL(_ link: String) -> URL? {
        let text = link.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let full = text.lowercased().hasPrefix("http") ? text : "https://\(text)"
        return URL(string: full)
    }
}
