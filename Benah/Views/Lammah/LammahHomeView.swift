// LammahHomeView.swift
// Figma: LammahHome-BeforeCreating, LammahHome-NewAccountEmpty (all _GhufranShehab_202406259)
// Task: L1 · Lammah list
//
// The Lammah tab, built the same way as the Jam'iya tab (JamiyaHomeView): title with a +
// to create, then my Lammahs grouped as Invitations, Planning, Upcoming and Completed.
// "Join with a code" is in the + menu (any module's code works there).

import SwiftUI

/// The list button: which group of my Lammahs is shown.
private enum LammahHomeFilter: String, CaseIterable, Identifiable {
    case all = "All", planning = "Planning", upcoming = "Upcoming", completed = "Completed"
    var id: Self { self }
}

struct LammahHomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var lammahs: [Lammah] = []
    @State private var hasLoaded = false
    /// Set when the list can't be loaded, so a failure never looks like "no Lammahs yet".
    @State private var loadError: String?
    @State private var reloadToken = 0
    @State private var showCreate = false
    /// The Lammah the host swiped to delete, while the confirmation is showing.
    @State private var lammahToDelete: Lammah?
    /// The Lammah being opened (from a card, a new Lammah or a notification).
    @State private var openLammahId: String?
    /// Why a tapped reminder has nothing left to do.
    @State private var reminderNotice: ReminderNotice?

    private struct ReminderNotice {
        let title: String
        let message: String
        /// Set when the Lammah can still be opened.
        let viewId: String?
    }
    @State private var showInvitations = false
    /// A Lammah tapped in Invitations: kept until the sheet has closed, then opened.
    @State private var tappedLammahId: String?
    @State private var showJoinWithCode = false
    @State private var filter = LammahHomeFilter.all
    /// The day tapped in "this week". nil = today.
    @State private var weekDay: Date?

    private var myId: String? { session.currentUser?.id }
    private var names: MemberNames { MemberNames.shared }

    private var invitations: [Lammah] { lammahs.filter { $0.listGroup(for: myId) == .invitation } }
    private var planning: [Lammah] { lammahs.filter { $0.listGroup(for: myId) == .planning } }
    private var upcoming: [Lammah] { lammahs.filter { $0.listGroup(for: myId) == .upcoming } }
    private var completed: [Lammah] { lammahs.filter { $0.listGroup(for: myId) == .completed } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                RestrictedBanner()
                PausedBanner(module: .lammah)

                if let loadError {
                    ErrorStateView(message: loadError) {
                        self.loadError = nil
                        hasLoaded = false
                        reloadToken += 1
                    }
                    .padding(.top, Space.s32)
                } else if hasLoaded && planning.isEmpty && upcoming.isEmpty && completed.isEmpty {
                    emptyState
                } else if !hasLoaded {
                    LammahListSkeleton()
                }

                if hasLoaded && loadError == nil && !(planning.isEmpty && upcoming.isEmpty && completed.isEmpty) {
                    LammahWeekCard(lammahs: lammahs.filter { $0.isConfirmed(for: myId) },
                                   selection: $weekDay) { openLammahId = $0 }
                        .padding(.top, Space.s8)
                }

                // Invitations: the envelope in the header.
                let groups = shownGroups
                // The list button sits on the first section, like the Qattah tab.
                ForEach(groups) { group in
                    section(group.rawValue, lammahs(in: group), showsFilter: group == groups.first)
                }
                if groups.isEmpty && !(planning.isEmpty && upcoming.isEmpty && completed.isEmpty) {
                    HStack {
                        Text("No \(filter.rawValue.lowercased()) Lammahs")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                        Spacer()
                        filterMenu
                    }
                    .padding(.top, Space.s8)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 110) // room for the floating tab bar
        }
        .scrollsToTopOnReselect()
        // Stays in place when the list is pulled or scrolled, like the Jam'iya and Qattah tabs.
        .fixedTabHeader { header }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openLammahId) { id in
            LammahDetailView(lammahId: id)
        }
        .sheet(isPresented: $showInvitations, onDismiss: {
            if let id = tappedLammahId { openLammahId = id }
            tappedLammahId = nil
        }) {
            InvitationsSheet(lammahs: invitations, onOpenLammah: { id in
                tappedLammahId = id
                showInvitations = false
            }) { names.name($0) }
        }
        .sheet(isPresented: $showJoinWithCode) { JoinWithCodeFlow() }
        .fullScreenCover(isPresented: $showCreate) {
            CreateLammahFlow { newId in openLammahId = newId }
        }
        .alert("Delete \(lammahToDelete?.title ?? "this Lammah")?",
               isPresented: Binding(get: { lammahToDelete != nil }, set: { if !$0 { lammahToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let lammah = lammahToDelete { Task { await delete(lammah) } }
            }
            Button("Keep it", role: .cancel) { lammahToDelete = nil }
        } message: {
            Text("Everyone invited will be told it was cancelled. This can't be undone.")
        }
        .task(id: "\(myId ?? "")-\(reloadToken)") { await listen() }
        // Opened from a notification (device banner or the in-app list).
        .onChange(of: NotificationRouter.shared.pendingLammahId, initial: true) { _, id in
            guard let id else { return }
            NotificationRouter.shared.pendingLammahId = nil
            if let reminder = NotificationRouter.shared.pendingLammahReminder, reminder.groupId == id {
                NotificationRouter.shared.pendingLammahReminder = nil
                Task { await open(reminder: reminder, lammahId: id) }
            } else {
                openLammahId = id
            }
        }
        .alert(reminderNotice?.title ?? "",
               isPresented: Binding(get: { reminderNotice != nil }, set: { if !$0 { reminderNotice = nil } }),
               presenting: reminderNotice) { notice in
            if let id = notice.viewId {
                Button("View Lammah") { openLammahId = id }
            }
            Button("OK", role: .cancel) {}
        } message: { notice in
            Text(notice.message)
        }
    }

    /// Same answer as tapping the reminder in the Notifications list.
    private func open(reminder: AppNotification, lammahId: String) async {
        guard let me = session.currentUser,
              let (result, title) = try? await LammahService(store: session.store, me: me).check(reminder),
              let text = result.message(title: title) else {
            openLammahId = lammahId
            return
        }
        reminderNotice = ReminderNotice(title: text.title, message: text.message,
                                        viewId: result.canView ? lammahId : nil)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text("Plan Lammahs together")
                .benahFont(.overline)
                .foregroundStyle(Color.benah.lammah)
            HStack(alignment: .center) {
                Text("Lammah")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Invitations (SF Symbol envelope), like the Jam'iya tab and Home.
                InvitationsButton(count: invitations.count,
                                  tint: Color.benah.lammah, fill: Color.benah.lammahTint) { showInvitations = true }
                Menu {
                    // Each one greyed out on its own when an admin paused it for me (30 Dec, Sarah).
                    Button { showCreate = true } label: { Label("Plan a Lammah", systemImage: "plus") }
                        .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.lammah, .create))
                    Button { showJoinWithCode = true } label: { Label("Join with a code", systemImage: "person.badge.plus") }
                        .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.lammah, .join))
                } label: {
                    BenahIconView(.plus, size: 18)
                        .foregroundStyle(Color.benah.lammah)
                        .frame(width: 36, height: 36)
                        .background(Color.benah.lammahTint, in: Circle())
                        .frame(width: 44, height: 44) // bigger tap area
                        .contentShape(Rectangle())
                }
                .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.lammah))
                .opacity(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.lammah) ? 0.4 : 1)
                .accessibilityLabel("Plan or join a Lammah")
            }
        }
    }

    // MARK: - Sections

    /// The sections the list button leaves in, without the empty ones.
    private var shownGroups: [LammahHomeFilter] {
        [.planning, .upcoming, .completed].filter { (filter == .all || filter == $0) && !lammahs(in: $0).isEmpty }
    }

    private func lammahs(in group: LammahHomeFilter) -> [Lammah] {
        switch group {
        case .all: planning + upcoming + completed
        case .planning: planning
        case .upcoming: upcoming
        case .completed: completed
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter) {
                ForEach(LammahHomeFilter.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            BenahIconView(.sliders, size: 18)
                .foregroundStyle(Color.benah.lammah)
                .frame(width: 36, height: 36)
                // Tinted, with a dot, only while some Lammahs are filtered out.
                .background(filter == .all ? Color.clear : Color.benah.lammahTint, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if filter != .all {
                        Circle().fill(Color.benah.lammah)
                            .frame(width: 10, height: 10)
                            .padding(2)
                            .background(Color.benah.bgCanvas, in: Circle())
                            .offset(x: 2, y: -2)
                    }
                }
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Filter")
        .accessibilityValue(filter.rawValue)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Lammah], showsFilter: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    Text(title)
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if showsFilter { filterMenu }
                }
                .frame(minHeight: 36)
                ForEach(items) { lammah in swipeableCard(lammah) }
            }
            .padding(.top, Space.s8)
        }
    }

    /// The host swipes a card left to delete it; everyone else gets the plain card.
    private func swipeableCard(_ lammah: Lammah) -> some View {
        SwipeActionsRow(actions: swipeActions(for: lammah)) {
            Button { openLammahId = lammah.id } label: { card(lammah) }
                .buttonStyle(.plain)
        }
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func swipeActions(for lammah: Lammah) -> [SwipeAction] {
        guard lammah.isHost(myId) else { return [] }
        return [SwipeAction(title: "Delete", icon: .trash, tint: Color.benah.danger) {
            lammahToDelete = lammah
        }]
    }

    /// Name, who organises it and where it stands, as three lines of text (no badges).
    private func card(_ lammah: Lammah) -> some View {
        let isHost = lammah.isHost(myId)
        return HStack(alignment: .top, spacing: Space.s12) {
            LammahIconTile(icon: lammah.isOver ? .check : .calendar)
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(lammah.title)
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(subtitle(lammah, isHost: isHost))
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                Text(detailText(lammah))
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.lammah)
            }
            Spacer(minLength: Space.s8)
            BenahIconView(.chevron, size: 14)
                .foregroundStyle(Color.benah.textTertiary)
                .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .benahCard()
        .accessibilityElement(children: .combine)
    }

    /// "You organise · 8 people" or "From Huda Kamal · 8 people".
    private func subtitle(_ lammah: Lammah, isHost: Bool) -> String {
        let people = "\(lammah.participantIds.count) \(lammah.participantIds.count == 1 ? "person" : "people")"
        let who = isHost ? "You organise" : "From \(names.name(lammah.hostId))"
        if let date = lammah.confirmedDate {
            return "\(who) · \(date.lammahShortDay)\(lammah.confirmedVenue.map { " · \($0.name)" } ?? "")"
        }
        return "\(who) · \(people)"
    }

    private func detailText(_ lammah: Lammah) -> String {
        switch lammah.stage {
        case .collectingAvailability:
            return "\(lammah.answeredAvailabilityCount) of \(lammah.memberCount) shared their days"
        case .dateVote:
            let voters = lammah.memberIds.filter(lammah.votesOnDate)
            return "\(voters.filter { lammah.hasVotedOnDate($0) }.count) of \(voters.count) voted"
        case .venueVote:
            guard lammah.isVenueVoteOpen else {
                return lammah.isHost(myId) ? "Add places to vote on" : "Waiting for places to vote on"
            }
            let voted = lammah.askedToVoteIds.filter { lammah.hasVotedOnVenue($0) }.count
            return "\(voted) of \(lammah.askedToVoteIds.count) voted on a place"
        case .confirmed, .completed:
            if lammah.isOver { return "\(lammah.memberCount) attended" }
            if lammah.isFinalised { return "\(lammah.attendingIds.count) going" }
            let answered = lammah.memberIds.filter { lammah.attendance?[$0] != nil }.count
            return "\(answered) of \(lammah.memberCount) answered about children"
        }
    }

    private var emptyState: some View {
        VStack(spacing: Space.s12) {
            LammahIconTile(size: 72)
            Text("No Lammahs yet")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Plan a get-together, find a date that suits everyone and share the costs fairly.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            // Grey when it can't be used, so it doesn't look pressable (30 Dec, Sarah).
            let cantPlan = session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.lammah, .create)
            Button("Plan a Lammah") { showCreate = true }
                .benahFont(.labelM)
                .foregroundStyle(cantPlan ? Color.benah.textTertiary : Color.benah.brandNavy)
                .disabled(cantPlan)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s32)
        .padding(.horizontal, Space.s16)
    }

    // MARK: - Data

    private func delete(_ lammah: Lammah) async {
        lammahToDelete = nil
        guard let me = session.currentUser else { return }
        do {
            try await LammahService(store: session.store, me: me).delete(lammah.id)
            toasts.show("\(lammah.title) was deleted. Everyone invited has been told.",
                        tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func listen() async {
        guard let myId else { return }
        do {
            for try await items in session.store.listen(Lammah.self, in: FirestorePath.lammahs,
                                                       whereArray: "participantIds", contains: myId) {
                lammahs = items.sorted { $0.createdAt > $1.createdAt }
                loadError = nil
                hasLoaded = true
                await names.load(items.map(\.hostId), from: session.store)
            }
        } catch {
            if !Task.isCancelled {
                loadError = "Your Lammahs couldn't be loaded. Check your connection and try again."
                print("⚠️ Lammah list: \(error)")
            }
            hasLoaded = true
        }
    }
}

/// Grey placeholders shaped like the Lammah cards while the list loads.
private struct LammahListSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            SkeletonBlock(width: 80, height: 12)
            ForEach(0..<3, id: \.self) { _ in
                HStack(alignment: .top, spacing: Space.s12) {
                    SkeletonBlock(width: 40, height: 40, cornerRadius: Radius.sm)
                    VStack(alignment: .leading, spacing: Space.s8) {
                        SkeletonBlock(width: 150, height: 18)
                        SkeletonBlock(width: 190, height: 12)
                        SkeletonBlock(width: 120, height: 12)
                    }
                    Spacer(minLength: 0)
                }
                .benahCard()
            }
        }
        .padding(.top, Space.s8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
