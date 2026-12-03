// PlanViews.swift
// After the date and place are fixed (Figma rows 2, 4, 5, 6 and 8):
//   ConfirmedPlan / PlaceFirst-FinalCheck / NeighboursDinner-FinalCheck (final check),
//   LammahDetails-* / PadelKarakNight-ConfirmedGuest / EidBrunch-Completed,
//   AttendanceChildren, Participants, OptionalCostsSetup and CostBreakdownReview.

import SwiftUI
import UIKit

// MARK: - Shared pieces

private func timeText(_ lammah: Lammah) -> String {
    guard let option = lammah.confirmedOption else { return "" }
    return LammahTime.describe(option.slot)
}

private func dateText(_ lammah: Lammah) -> String {
    guard let option = lammah.confirmedOption else { return "" }
    return LammahDay.long(option.day)
}

/// "Thu 10 Dec at 6:00 pm": 6 pm the day before.
private func dayBeforeText(_ lammah: Lammah) -> String {
    guard let option = lammah.confirmedOption else { return "" }
    return "\(LammahDay.short(LammahDay.addDays(-1, to: option.day))) at 6:00 pm"
}

/// Title + status badge at the top of plan screens.
private struct PlanTitle: View {
    let title: String
    let badge: String
    let tone: BadgeTone

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            Text(title).benahFont(.title1).foregroundStyle(Color.benah.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s8)
            StatusBadge(badge, tone: tone).padding(.top, 6)
        }
    }
}

/// "You + 2 children = 2 shares · 1 × 1.0 + 2 × 0.5 = 2.0 shares → BHD 36.000"
struct HouseholdCard: View {
    let lammah: Lammah
    let attendance: Attendance
    let userId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            OverlineLabel("Your household", color: Color.benah.lammah)
            if attendance.going {
                Text(headline).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                if let detail { Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary) }
            } else {
                Text("Not going · nothing to pay").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            }
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var costs: LammahCosts? { lammah.confirmedVenue?.costs }
    private var weight: Double { costs?.split == .equal ? 1 : (costs?.childWeight ?? 0.5) }
    private var shares: Double { 1 + Double(attendance.children) * weight }

    private var headline: String {
        let sharesText = shares == shares.rounded() ? "\(Int(shares))" : CostBreakdown.weightText(shares)
        let unit = shares == 1 ? "share" : "shares"
        switch attendance.children {
        case 0: return "Just you = 1 share"
        case 1: return "You + 1 child = \(sharesText) \(unit)"
        default: return "You + \(attendance.children) children = \(sharesText) \(unit)"
        }
    }

    private var detail: String? {
        guard let costs else { return nil }
        var preview = lammah
        preview.attendance[userId] = attendance
        let amount = CostBreakdown(lammah: preview, costs: costs).amount(for: userId)
        let w = CostBreakdown.weightText(weight)
        let formula = attendance.children == 0
            ? "1 × 1.0 = 1.0 share"
            : "1 × 1.0 + \(attendance.children) × \(w) = \(CostBreakdown.weightText(shares)) shares"
        return "\(formula) → \(amount.formatted())"
    }
}

/// Going / Not going + "How many children are coming?"
struct AttendanceEditor: View {
    @Binding var attendance: Attendance

    var body: some View {
        VStack(spacing: Space.s12) {
            VStack(spacing: 0) {
                RadioRow(title: "Going", isSelected: attendance.going) { attendance.going = true }
                RadioRow(title: "Not going", isSelected: !attendance.going) {
                    attendance.going = false
                    attendance.children = 0
                }
            }
            .benahCard()

            if attendance.going {
                VStack(alignment: .leading, spacing: Space.s12) {
                    HStack(spacing: Space.s12) {
                        IconTile(icon: .child, size: 36)
                        Text("How many children are coming?").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    }
                    CompactCountStepper(value: $attendance.children)
                }
                .benahCard()
            }
        }
    }
}

/// Attendance numbers, your answer (optional) and everyone's.
private struct AttendanceCard: View {
    let lammah: Lammah
    var editable = false
    var showsEveryone = false
    var completed = false
    var onUpdateMine: (() -> Void)? = nil

    @Environment(LammahFeed.self) private var feed

    private var uid: String { feed.currentUserId ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                Text("Attendance").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if showsEveryone {
                    let answered = lammah.joinedIds.filter { lammah.attendance[$0] != nil }.count
                    StatusBadge("\(answered) of \(lammah.joinedIds.count) confirmed", tone: .success)
                } else if let onUpdateMine {
                    LinkButton(title: "Update mine", action: onUpdateMine)
                }
            }
            StatTiles(items: [
                ("\(lammah.goingIds.count)", completed ? "Adults attended" : "Adults going"),
                ("\(lammah.childrenGoing)", "Children"),
                ("\(lammah.notGoingIds.count)", completed ? "Didn't come" : "Not going"),
            ])

            if editable {
                Text("Your attendance").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                AttendanceEditor(attendance: Binding(
                    get: { lammah.attendance(of: uid) },
                    set: { save($0) }))
                HouseholdCard(lammah: lammah, attendance: lammah.attendance(of: uid), userId: uid)
            }

            if showsEveryone {
                Text("Everyone").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                VStack(spacing: 0) {
                    ForEach(lammah.joinedIds, id: \.self) { id in
                        let a = lammah.attendance(of: id)
                        PersonRow(initials: feed.initials(id), name: feed.name(id),
                                  subtitle: a.going ? CostBreakdown.householdText(children: a.children) : "Not available") {
                            if !a.going {
                                StatusBadge("Not going", tone: .danger)
                            } else if lammah.attendance[id] != nil {
                                StatusBadge("Confirmed", tone: .success)
                            } else {
                                StatusBadge("Waiting", tone: .warning)
                            }
                        }
                        .padding(.vertical, Space.s8)
                        Divider()
                    }
                }
            }
        }
        .benahCard()
    }

    private func save(_ attendance: Attendance) {
        var copy = lammah
        copy.attendance[uid] = attendance
        Task { await feed.save(copy) }
    }
}

/// Costs summary with "Cost details" and the linked Qattah.
private struct CostsCard: View {
    let lammah: Lammah
    var showsButtons = true
    var completed = false

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text("Costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if completed && lammah.confirmedVenue?.costs != nil {
                    StatusBadge(lammah.everyonePaid ? "Paid" : "Collecting", tone: lammah.everyonePaid ? .success : .warning)
                } else if lammah.linkedQattahId != nil {
                    StatusBadge("Linked Qattah", tone: .success)
                }
            }
            if let costs = lammah.confirmedVenue?.costs {
                let breakdown = CostBreakdown(lammah: lammah, costs: costs)
                KeyValueRow(label: costs.insurance == nil ? costs.label : "\(costs.label) + insurance",
                            value: costs.total.formatted())
                KeyValueRow(label: "Split", value: breakdown.splitText)
                KeyValueRow(label: showsButtons ? "Your household share" : "Your share",
                            value: breakdown.amount(for: uid).formatted(), valueColor: Color.benah.qattah)
                if !showsButtons && lammah.linkedQattahId != nil && !completed {
                    Button { openQattah() } label: {
                        KeyValueRow(label: "Payment", value: "Qattah · open ›")
                    }
                    .buttonStyle(.plain)
                }
                if showsButtons {
                    HStack(spacing: Space.s8) {
                        Button { navigator.push(.costBreakdown(lammah.id)) } label: {
                            Text("Cost details").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.benah(.secondary, size: .small))
                        Button { qattahTapped(breakdown) } label: {
                            Text(lammah.linkedQattahId == nil ? "Create Qattah" : "Open Qattah").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.benah(.secondary, size: .small))
                        .disabled(lammah.linkedQattahId == nil && !isHost)
                    }
                    .padding(.top, Space.s4)
                }
            } else {
                KeyValueRow(label: lammah.placeName.isEmpty ? "Place" : lammah.placeName, value: "Free")
            }
            if isHost && showsButtons {
                LinkButton(title: lammah.confirmedVenue?.costs == nil ? "+ Add costs" : "Edit costs") {
                    navigator.push(.costs(lammah.id))
                }
                .padding(.top, Space.s4)
            }
        }
        .benahCard()
    }

    private func qattahTapped(_ breakdown: CostBreakdown) {
        if lammah.linkedQattahId == nil {
            Task {
                if let id = await feed.createLinkedQattah(for: lammah, breakdown: breakdown) {
                    var copy = lammah
                    copy.linkedQattahId = id
                    await feed.save(copy)
                    toasts.show("Linked Qattah created")
                }
            }
        } else {
            openQattah()
        }
    }

    private func openQattah() {
        toasts.show("The Qattah opens in the Qattah tab once that feature is merged", tone: .info)
    }
}

/// Payment reminders + day-before reminder.
private struct RemindersCard: View {
    let lammah: Lammah
    @Environment(LammahFeed.self) private var feed

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Reminders").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            if lammah.confirmedVenue?.costs != nil {
                Toggle(isOn: binding(\.paymentReminders)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Payment reminders").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text("3 days before the deadline").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .toggleStyle(.benah)
                Divider()
            }
            Toggle(isOn: binding(\.dayBeforeReminder)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Day-before reminder").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(dayBeforeText(lammah)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .toggleStyle(.benah)
        }
        .benahCard()
    }

    private func binding(_ keyPath: WritableKeyPath<Lammah, Bool>) -> Binding<Bool> {
        Binding(get: { lammah[keyPath: keyPath] },
                set: { value in
                    var copy = lammah
                    copy[keyPath: keyPath] = value
                    Task { await feed.save(copy) }
                })
    }
}

// MARK: - Final check

struct FinalCheckView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var isHost: Bool { lammah.isHost(feed.currentUserId) }

    var body: some View {
        LammahScreen(title: "", trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            PlanTitle(title: lammah.title, badge: "Final check", tone: .warning)
            LammahHeroCard(date: dateText(lammah), time: timeText(lammah), place: lammah.placeName)
            AttendanceCard(lammah: lammah, editable: true, showsEveryone: true)
            CostsCard(lammah: lammah)
            RemindersCard(lammah: lammah)
            if !isHost {
                InfoBanner(text: "\(feed.firstName(lammah.hostId)) confirms the Lammah once everyone has said whether they're coming.", tone: .info)
            }
        } bottom: {
            if isHost {
                Button("Confirm Lammah") { confirm() }
                    .buttonStyle(.benah(.primary))
            }
        }
    }

    private func confirm() {
        var copy = lammah
        copy.stage = .confirmed
        Task { await feed.save(copy) }
        toasts.show("\(lammah.title) is confirmed")
    }
}

// MARK: - Details (confirmed / completed)

struct LammahDetailsView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var showMenu = false

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var completed: Bool { lammah.stage == .completed }
    private var going: Bool { lammah.attendance(of: uid).going }

    var body: some View {
        LammahScreen(title: "", trailingIcon: .more, trailingLabel: "More", trailingAction: { showMenu = true }) {
            PlanTitle(title: lammah.title, badge: completed ? "Completed" : "Confirmed", tone: completed ? .neutral : .success)
            banner
            LammahHeroCard(date: dateText(lammah), time: timeText(lammah), place: placeLine)
            AttendanceCard(lammah: lammah, completed: completed,
                           onUpdateMine: completed ? nil : { navigator.push(.attendance(lammah.id)) })
            CostsCard(lammah: lammah, showsButtons: false, completed: completed)
            if !completed { RemindersCard(lammah: lammah) }
        }
        .confirmationDialog(lammah.title, isPresented: $showMenu, titleVisibility: .visible) {
            Button("Participants") { navigator.push(.participants(lammah.id)) }
            if !completed {
                Button("Update my attendance") { navigator.push(.attendance(lammah.id)) }
            }
            if lammah.confirmedVenue?.costs != nil {
                Button("Cost breakdown") { navigator.push(.costBreakdown(lammah.id)) }
            }
            Button("Copy join code (\(lammah.joinCode))") {
                UIPasteboard.general.string = lammah.joinCode
                toasts.show("Code copied", tone: .info)
            }
            if isHost && !completed {
                Button("Mark as completed") { markCompleted() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var placeLine: String {
        guard let venue = lammah.confirmedVenue else { return "" }
        return venue.name
    }

    @ViewBuilder
    private var banner: some View {
        if completed {
            let attended = lammah.goingIds.count + lammah.childrenGoing
            InfoBanner(title: "Thanks for coming",
                       text: "\(attended) people attended." + (lammah.everyonePaid ? " Everyone has paid their share." : ""),
                       tone: .success)
        } else if going {
            InfoBanner(title: "You're going",
                       text: isHost
                        ? "You're organising. See everyone at \(lammah.placeName)!"
                        : "\(feed.name(lammah.hostId, markYou: false)) is organising. See you there!",
                       tone: .success)
        } else {
            InfoBanner(title: "You're not going", text: "Changed your mind? Update your attendance.", tone: .warning)
        }
    }

    private func markCompleted() {
        var copy = lammah
        copy.stage = .completed
        Task { await feed.save(copy) }
        toasts.show("Marked as completed")
    }
}

// MARK: - Your attendance

struct AttendanceView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var attendance = Attendance()
    @State private var loaded = false

    private var uid: String { feed.currentUserId ?? "" }

    var body: some View {
        LammahScreen(title: "Your attendance") {
            LammahHeading(title: "Are you coming?")
            AttendanceEditor(attendance: $attendance)
            HouseholdCard(lammah: lammah, attendance: attendance, userId: uid)
        } bottom: {
            Button("Save attendance") { save() }
                .buttonStyle(.benah(.primary))
        }
        .onAppear {
            if !loaded {
                attendance = lammah.attendance(of: uid)
                loaded = true
            }
        }
    }

    private func save() {
        var copy = lammah
        copy.attendance[uid] = attendance
        Task { await feed.save(copy) }
        toasts.show("Attendance saved")
        navigator.pop()
    }
}

// MARK: - Participants

struct ParticipantsView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(ToastCenter.self) private var toasts
    @State private var showAddPeople = false

    private var isHost: Bool { lammah.isHost(feed.currentUserId) }

    private var people: [String] {
        [lammah.hostId] + lammah.participantIds.filter { $0 != lammah.hostId && lammah.status(of: $0) != .declined }
    }

    var body: some View {
        LammahScreen(title: "Participants") {
            LammahHeading(title: "Who's in")
            CardList(items: people.map { PersonID(id: $0) }) { person in
                let id = person.id
                PersonRow(initials: feed.initials(id), name: feed.name(id), subtitle: subtitle(for: id)) {
                    switch lammah.status(of: id) ?? .declined {
                    case .joined where id == lammah.hostId: StatusBadge("Host", tone: .neutral)
                    case .joined: StatusBadge("Joined", tone: .success)
                    case .invited: StatusBadge("Invited", tone: .warning)
                    default: EmptyView()
                    }
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Join code").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    Text(lammah.joinCode).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                }
                Spacer()
                Button {
                    UIPasteboard.general.string = lammah.joinCode
                    toasts.show("Code copied", tone: .info)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc").benahFont(.labelM)
                }
                .buttonStyle(.benah(.secondary, size: .small, fullWidth: false))
            }
            .benahCard()
        } bottom: {
            if isHost {
                Button("+ Add people") { showAddPeople = true }
                    .buttonStyle(.benah(.primary))
            }
        }
        .sheet(isPresented: $showAddPeople) {
            AddPeopleSheet(excluded: Set(lammah.participantIds.filter { lammah.status(of: $0) != .declined })) { added in
                var copy = lammah
                for person in added {
                    if !copy.participantIds.contains(person.id) { copy.participantIds.append(person.id) }
                    copy.memberStatus[person.id] = .invited
                    copy.memberSource[person.id] = "Invited just now · waiting to accept"
                }
                Task { await feed.save(copy) }
                toasts.show(added.count == 1 ? "1 person invited" : "\(added.count) people invited")
            }
        }
    }

    private func subtitle(for id: String) -> String? {
        if id == lammah.hostId { return "Organiser" }
        return lammah.memberSource[id]
    }
}

// MARK: - Lammah costs

struct LammahCostsView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var hasCosts = true
    @State private var draft = CostDraft()
    @State private var showErrors = false
    @State private var loaded = false

    var body: some View {
        LammahScreen(title: "Lammah costs") {
            ToggleCard(title: "This Lammah has costs", subtitle: "Turn off for a free Lammah", isOn: $hasCosts)
            if hasCosts {
                BenahTextField(label: "What is it for?", text: $draft.label, placeholder: "Camp rental")
                CostFields(draft: $draft, showErrors: showErrors)
            } else {
                InfoBanner(text: "Nobody pays anything for this Lammah.", tone: .info)
            }
        } bottom: {
            Button(hasCosts ? "Review shares" : "Save") { save() }
                .buttonStyle(.benah(.primary))
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let existing = lammah.confirmedVenue?.costs
            draft = CostDraft(existing)
            if existing == nil { draft.label = "Venue" }
            hasCosts = existing != nil || lammah.confirmedVenue == nil
        }
    }

    private func save() {
        if hasCosts && !draft.isValid {
            showErrors = true
            return
        }
        var copy = lammah
        let costs = hasCosts ? draft.costs : nil
        if let index = copy.venues.firstIndex(where: { $0.id == copy.confirmedVenueId }) {
            copy.venues[index].costs = costs
        } else if hasCosts {
            let venue = Venue(id: feed.newId(), name: "Venue", suggestedBy: copy.hostId, costs: costs)
            copy.venues.append(venue)
            copy.confirmedVenueId = venue.id
        }
        Task { await feed.save(copy) }
        if hasCosts {
            navigator.pop()
            navigator.push(.costBreakdown(lammah.id))
        } else {
            toasts.show("This Lammah is free")
            navigator.pop()
        }
    }
}

// MARK: - Cost breakdown

struct CostBreakdownView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var isHost: Bool { lammah.isHost(feed.currentUserId) }

    var body: some View {
        LammahScreen(title: "Cost breakdown") {
            if let costs = lammah.confirmedVenue?.costs {
                let b = CostBreakdown(lammah: lammah, costs: costs)
                LammahHeading(title: "\(costs.total.formatted()) split \(costs.split == .weighted ? "by weight" : "equally")")

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("How it is calculated").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    if costs.split == .weighted {
                        KeyValueRow(label: "\(b.adults) adults × 1.0", value: shares(Double(b.adults)))
                        KeyValueRow(label: "\(b.children) children × \(CostBreakdown.weightText(costs.childWeight))",
                                    value: shares(Double(b.children) * costs.childWeight))
                    } else {
                        KeyValueRow(label: "\(b.adults + b.children) people × 1", value: shares(b.totalShares))
                    }
                    Divider()
                    KeyValueRow(label: "Total", value: shares(b.totalShares))
                    KeyValueRow(label: "Venue per share", value: b.venuePerShare.formatted())
                    if costs.insurance != nil {
                        KeyValueRow(label: "Insurance per share", value: b.insurancePerShare.formatted())
                    }
                    KeyValueRow(label: "One share", value: b.oneShare.formatted())
                    if costs.split == .weighted {
                        KeyValueRow(label: "Adult · Child", value: "\(b.oneShare.formatted()) · \(b.childShare.formatted())")
                    }
                }
                .benahCard()

                CardList(items: b.rows) { row in
                    PersonRow(initials: feed.initials(row.userId), name: feed.name(row.userId),
                              subtitle: CostBreakdown.householdText(children: row.children)) {
                        Text(row.amount.formatted()).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    }
                }

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Totals").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    KeyValueRow(label: "Venue", value: costs.venuePrice.formatted())
                    if let insurance = costs.insurance {
                        KeyValueRow(label: "Insurance (refundable)", value: insurance.formatted())
                    }
                    Divider()
                    KeyValueRow(label: "Total", value: costs.total.formatted())
                    if let deposit = costs.deposit {
                        Divider()
                        KeyValueRow(label: "Deposit (part of venue)", value: deposit.formatted())
                        if let due = costs.depositDeadline {
                            KeyValueRow(label: "Deposit due", value: LammahDay.shortWithYear(due))
                        }
                    }
                }
                .benahCard()
            } else {
                LammahHeading(title: "No costs", subtitle: "This Lammah is free.")
            }
        } bottom: {
            if let costs = lammah.confirmedVenue?.costs, isHost || lammah.linkedQattahId != nil {
                Button(lammah.linkedQattahId == nil ? "Create linked Qattah" : "Open Qattah") {
                    if lammah.linkedQattahId == nil {
                        createQattah(CostBreakdown(lammah: lammah, costs: costs))
                    } else {
                        toasts.show("The Qattah opens in the Qattah tab once that feature is merged", tone: .info)
                    }
                }
                .buttonStyle(.benah(.primary))
            }
        }
    }

    private func shares(_ value: Double) -> String {
        "\(CostBreakdown.weightText(value)) \(value == 1 ? "share" : "shares")"
    }

    private func createQattah(_ breakdown: CostBreakdown) {
        Task {
            if let id = await feed.createLinkedQattah(for: lammah, breakdown: breakdown) {
                var copy = lammah
                copy.linkedQattahId = id
                await feed.save(copy)
                toasts.show("Linked Qattah created")
            }
        }
    }
}
