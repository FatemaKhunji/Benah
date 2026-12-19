// LammahPlanView.swift
// Figma: ConfirmedPlan, LammahDetails-FamilyWinterCamp / -CousinsFarmNight / -NeighboursDinner,
//        PadelKarakNight-ConfirmedGuest, LammahHome-PlanConfirmed, LammahHome-PlaceFirst-Confirmed
//        (all _GhufranShehab_202406259)
// Task: L8 · The confirmed plan
//
// What every member sees once the date and place are fixed: the "confirm my attendance" page.
// One page, top to bottom:
//   • when and where (the Lammah's details)
//   • "Are you coming?" with the children count
//   • the costs with my share, only when the Lammah costs money (all the details are here)
//   • host only: who is coming (who answered), costs set-up and "Mark as completed"
// After the Lammah is completed the same details stay, without the questions.

import SwiftUI

struct LammahPlanView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var busy = false
    @State private var confirmComplete = false
    /// My answer while I'm choosing: starts as my saved answer, or "coming" before I answer.
    @State private var coming = true
    @State private var children = 0
    @State private var didLoad = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var isCompleted: Bool { lammah.stage == .completed }
    private var isMember: Bool { myId.map { lammah.memberIds.contains($0) } ?? false }
    private var isWeighted: Bool { lammah.confirmedVenue?.cost?.split == .weighted }

    /// My saved answer, nil before I answer.
    private var savedAnswer: Bool? { myId.flatMap { lammah.attendance?[$0] } }
    private var savedChildren: Int { myId.flatMap { lammah.childrenCount[$0] } ?? 0 }
    /// Nothing to save: I answered already and haven't changed it.
    private var isUnchanged: Bool {
        guard let savedAnswer else { return false }
        return savedAnswer == coming && (!coming || savedChildren == children)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                whenAndWhere
                if isMember && !isCompleted {
                    LammahAttendanceForm(coming: $coming, children: $children, isWeighted: isWeighted)
                }
                // Costs appear only when there is a cost, with all the details in this page.
                costsCard
                if isHost { hostSection }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if !isCompleted { bottomBar }
        }
        .alert("Mark \(lammah.title) as completed?", isPresented: $confirmComplete) {
            Button("Mark as completed") { Task { await complete() } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text("Everyone will be told it's done.")
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            coming = savedAnswer ?? true
            children = savedChildren
        }
    }

    // MARK: - Details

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

    // MARK: - Costs (only when the Lammah costs money)

    @ViewBuilder
    private var costsCard: some View {
        if lammah.hasCosts {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    Text("Costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    if lammah.linkedQattahId != nil { StatusBadge("Linked Qattah", tone: .qattah) }
                }

                if let venue = lammah.confirmedVenue, let cost = venue.cost {
                    costRow(venue.name, cost.price.formatted())
                    if let deposit = cost.deposit {
                        costRow("Booking deposit",
                                deposit.formatted() + (cost.depositDeadline.map { " · by \($0.lammahShortDay)" } ?? ""))
                    }
                    if let insurance = cost.insurance {
                        costRow("Insurance (returned after)", insurance.formatted())
                    }
                    costRow("Split", cost.split == .weighted ? "Weighted · child = 0.5" : "Equal")
                }
                ForEach(lammah.optionalCosts) { item in
                    costRow(item.title, item.amount.formatted() + (item.isShared ? "" : " each"))
                }
                Divider()
                costRow("Total shared", lammah.sharedTotal.formatted())
                if let myId, let share = lammah.costShares()[myId] {
                    costRow("Your share", share.formatted(), strong: true)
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
                        linkLabel("Edit costs")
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

    // MARK: - Host only: who is coming

    private var hostSection: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            attendanceCard
            if !lammah.hasCosts && !isCompleted {
                NavigationLink {
                    LammahCostsSetupView(lammah: lammah)
                } label: {
                    linkLabel("Set up costs")
                        .benahCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var attendanceCard: some View {
        let members = lammah.memberIds
        let answered = members.filter { lammah.attendance?[$0] != nil }.count
        let notGoing = members.filter { lammah.attendance?[$0] == false }.count
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack {
                Text("Attendance").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                // Plain text, no grey badge.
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

    /// Someone who hasn't answered yet shows just their name: no "not answered" text.
    private func personRow(_ id: String) -> some View {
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

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        if isMember {
            BottomActionBar {
                Button {
                    Task { await saveAttendance() }
                } label: {
                    if busy {
                        ProgressView().tint(Color.benah.textOnBrand)
                    } else {
                        Text(savedAnswer == nil ? "Confirm my attendance" : "Update my attendance")
                    }
                }
                .buttonStyle(.benah(.primary))
                .disabled(busy || isUnchanged)
                if isHost {
                    Button("Mark as completed") { confirmComplete = true }
                        .buttonStyle(.benah(.secondary))
                        .disabled(busy)
                }
            }
        }
    }

    // MARK: - Actions

    private func saveAttendance() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me)
                .setAttendance(lammah.id, coming: coming, children: coming ? children : 0)
            toasts.show(coming ? "Got it, you're coming." : "Got it, you're not coming.",
                        tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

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
