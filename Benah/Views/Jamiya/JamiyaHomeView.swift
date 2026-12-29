// JamiyaHomeView.swift
// Figma: JamiyaList_FatimaAlrafaei_202406461, JamiyaList-NewAccountEmpty_FatimaAlrafaei_202406461
// Task: J1 · Jam'iya list
//
// The Jam'iya tab: title with a + to create, then my Jam'iyas grouped by status.
// "Join with a code" is in the + menu (any module's code works there).

import SwiftUI

struct JamiyaHomeView: View {
    @Environment(AppSession.self) private var session

    @State private var jamiyas: [Jamiya] = []
    @State private var hasLoaded = false
    /// Set when the list can't be loaded (no connection, refused by the rules…), so a
    /// failure never looks like "you have no Jam'iyas yet".
    @State private var loadError: String?
    @State private var reloadToken = 0
    @State private var showCreate = false
    @State private var showJoinWithCode = false
    @State private var openJamiyaId: String?
    @State private var showInvitations = false
    @State private var filter = JamiyaFilter.all

    private var myId: String? { session.currentUser?.id }
    private var names: MemberNames { MemberNames.shared }

    // Same grouping as Home (Jamiya.listGroup), so both screens always agree.
    private var invitations: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .invitation } }
    private var waiting: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .waiting } }
    private var active: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .active } }
    private var completed: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .completed } }

    /// Something to pay, repay or check: the same ones as under "Needs you" on Home.
    private var needsAction: [Jamiya] {
        guard let myId else { return [] }
        return (active + completed).filter { HomeActivity(jamiya: $0, me: myId).needsAction }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                // Small coloured caption, big title, round tinted buttons (Home uses the same header).
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Monthly rotating savings")
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.jamiya)
                    HStack(alignment: .center) {
                        Text("Jam'iya")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        // Invitations (SF Symbol envelope), with a count badge when there are any.
                        InvitationsButton(count: invitations.count) { showInvitations = true }
                        Menu {
                            Button { showCreate = true } label: { Label("Create a Jam'iya", systemImage: "plus") }
                                .disabled(session.currentUser?.isLimited == true)
                            Button { showJoinWithCode = true } label: { Label("Join with a code", systemImage: "person.badge.plus") }
                                .disabled(session.currentUser?.isLimited == true)
                        } label: {
                            BenahIconView(.plus, size: 18)
                                .foregroundStyle(Color.benah.brandNavy)
                                .frame(width: 36, height: 36)
                                .background(Color.benah.brandNavyTint, in: Circle())
                                .frame(width: 44, height: 44) // bigger tap area
                                .contentShape(Rectangle())
                        }
                        .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.jamiya))
                        .opacity(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.jamiya) ? 0.4 : 1)
                        .accessibilityLabel("Create or join a Jam'iya")
                    }
                }
                .padding(.top, Space.s16)

                RestrictedBanner()
                PausedBanner(module: .jamiya)

                if let loadError {
                    ErrorStateView(message: loadError) {
                        self.loadError = nil
                        hasLoaded = false
                        reloadToken += 1
                    }
                    .padding(.top, Space.s32)
                } else if hasLoaded && waiting.isEmpty && active.isEmpty && completed.isEmpty {
                    emptyState
                } else if !hasLoaded {
                    listSkeleton
                }

                // Invitations: the envelope button beside + (also on Home and in notifications).
                sections
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 110) // room for the floating tab bar
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openJamiyaId) { id in
            JamiyaDetailView(jamiyaId: id)
        }
        .sheet(isPresented: $showJoinWithCode) { JoinWithCodeFlow() }
        .sheet(isPresented: $showInvitations) {
            InvitationsSheet(jamiyas: invitations, showsModule: false) { names.name($0) }
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow { newId in openJamiyaId = newId }
        }

        .task(id: "\(myId ?? "")-\(reloadToken)") { await listen() }
        // Opened from a notification (device banner or the in-app list).
        .onChange(of: NotificationRouter.shared.pendingJamiyaId, initial: true) { _, id in
            guard let id else { return }
            openJamiyaId = id
            NotificationRouter.shared.pendingJamiyaId = nil
        }
    }

    // MARK: - Sections

    /// The sections the filter keeps. The filter button sits on the first one, like the Qattah tab.
    @ViewBuilder private var sections: some View {
        let all: [(filter: JamiyaFilter, items: [Jamiya])] = [(.waiting, waiting), (.active, active), (.completed, completed)]
        let filled = all.filter { !$0.items.isEmpty }
        // One section: nothing to filter, so no button and everything shows.
        let canFilter = filled.count > 1
        let shown = filled.filter { !canFilter || filter == .all || filter == $0.filter }
        // Only without a filter. Each Jam'iya is on the page once.
        let urgent = !canFilter || filter == .all ? needsAction : []
        let urgentIds = Set(urgent.map(\.id))
        let rest = shown.map { (filter: $0.filter, items: $0.items.filter { !urgentIds.contains($0.id) }) }.filter { !$0.items.isEmpty }
        section("Needs your action", urgent, showsFilter: canFilter)
        ForEach(rest, id: \.filter) { group in
            section(group.filter.rawValue, group.items, showsFilter: canFilter && urgent.isEmpty && group.filter == rest.first?.filter)
        }
        if shown.isEmpty && !filled.isEmpty {
            HStack {
                Text(filter.emptyText)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                Spacer()
                filterMenu
            }
            .padding(.top, Space.s8)
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter) {
                ForEach(JamiyaFilter.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            BenahIconView(.sliders, size: 18)
                .foregroundStyle(filter == .all ? Color.benah.brandNavy : Color.benah.jamiya)
                .frame(width: 36, height: 36)
                .background(filter == .all ? Color.clear : Color.benah.jamiyaTint, in: Circle())
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Filter")
        .accessibilityValue(filter.rawValue)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Jamiya], showsFilter: Bool) -> some View {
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
                ForEach(items) { jamiya in
                    Button { openJamiyaId = jamiya.id } label: { card(jamiya) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, Space.s8)
        }
    }

    private func card(_ jamiya: Jamiya) -> some View {
        let isHost = jamiya.isHost(myId)
        return VStack(alignment: .leading, spacing: Space.s12) {
            // No icon: it was the same on every card in this tab.
            VStack(alignment: .leading, spacing: 2) {
                // Only the name shares its row with the badge.
                HStack(alignment: .top, spacing: Space.s8) {
                    Text(jamiya.name)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer(minLength: 0)
                    // No "Participant" badge: the "Hosted by" line below already says it.
                    if isHost { StatusBadge("Host", tone: .brand).fixedSize() }
                }
                Group {
                    Text("\(jamiya.monthlyContribution.formatted()) a month")
                    if !isHost {
                        Text("Hosted by \(names.name(jamiya.hostId))")
                    } else if let starts = startText(jamiya) {
                        Text(starts)
                    }
                }
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            }

            HStack(spacing: Space.s8) {
                if jamiya.status == .waiting {
                    JoinedCircles(initials: jamiya.joinedIds.map { names.name($0).initials },
                                  places: jamiya.memberCount)
                }
                Text(jamiya.cardDetail(for: myId))
                    .benahFont(.captionStrong)
                    .foregroundStyle(jamiya.status == .active && jamiya.isLate(myId ?? "") ? Color.benah.danger : Color.benah.textSecondary)
            }
        }
        .multilineTextAlignment(.leading)
        .benahCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(jamiya.name)")
    }

    /// "Starts 1 Jan" while waiting. Nothing without a date, or once that date has passed.
    private func startText(_ jamiya: Jamiya) -> String? {
        guard jamiya.status == .waiting, let start = jamiya.startDate, jamiya.daysUntilStart() >= 0 else { return nil }
        return "Starts \(start.formatted(Date.FormatStyle.dateTime.day().month(.abbreviated).inBahrain))"
    }

    /// Grey placeholder cards while the list loads (instead of a spinner).
    private var listSkeleton: some View {
        VStack(spacing: Space.s12) {
            ForEach(0..<3, id: \.self) { _ in
                SkeletonBlock(height: 110, cornerRadius: Radius.lg)
            }
        }
        .padding(.top, Space.s8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    /// The Jam'iya icon in a small tile (like Lammah's), a headline, one line, and the two ways to start.
    private var emptyState: some View {
        VStack(spacing: Space.s16) {
            JamiyaIconTile(size: 72)
                .accessibilityHidden(true)
            Text("Start your first Jam'iya")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Save together with people you trust. Each month, one of you takes the full pot.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            VStack(spacing: Space.s8) {
                Button("Create a Jam'iya") { showCreate = true }
                    .buttonStyle(.benah(.primary))
                    .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.jamiya, .create))
                Button("Join with a code") { showJoinWithCode = true }
                    .buttonStyle(.benah(.secondary))
                    .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.jamiya, .join))
            }
            .padding(.top, Space.s8)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 460)
        .padding(.horizontal, Space.s16)
    }

    // MARK: - Data

    private func listen() async {
        guard let myId else { return }
        do {
            for try await items in session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                       whereArray: "memberIds", contains: myId) {
                jamiyas = items.sorted { $0.createdAt > $1.createdAt }
                loadError = nil
                hasLoaded = true
                await names.load(items.map(\.hostId), from: session.store)
                if let me = session.currentUser {
                    let service = JamiyaService(store: session.store, me: me)
                    for jamiya in items where jamiya.isDueToStart { await service.autoStartIfDue(jamiya.id) }
                }
                // The initials in the "Waiting to start" circles.
                await names.load(waiting.flatMap { $0.joinedIds.prefix(JoinedCircles.maxCircles) }, from: session.store)
            }
        } catch {
            if !Task.isCancelled {
                loadError = "Your Jam'iyas couldn't be loaded. Check your connection and try again."
                print("⚠️ Jam'iya list: \(error)")
            }
            hasLoaded = true
        }
    }
}

/// Who has joined, as small overlapping initials, with one dashed circle
/// while anyone is still missing. More than four people: the first three and "+2" for the rest.
private struct JoinedCircles: View {
    static let maxCircles = 4

    let initials: [String]
    let places: Int

    private var shown: Int { initials.count > Self.maxCircles ? Self.maxCircles - 1 : initials.count }
    private var hidden: Int { initials.count - shown }
    private var hasOpenPlaces: Bool { initials.count < places }

    var body: some View {
        HStack(spacing: -4) {
            ForEach(0..<shown, id: \.self) { index in
                AvatarView(initials: initials[index], size: .small)
                    .background(ring)
            }
            if hidden > 0 {
                Text("+\(hidden)")
                    .font(.custom("PlusJakartaSans-Bold", size: 10))
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Color.benah.bgSunken, in: Circle())
                    .background(ring)
            }
            if hasOpenPlaces {
                Circle()
                    .strokeBorder(Color.benah.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
                    .frame(width: 24, height: 24)
                    .background(ring)
            }
        }
        .accessibilityHidden(true) // "2 of 3 joined" is read next to it
    }

    /// A card-coloured edge that separates overlapping circles.
    private var ring: some View {
        Circle().fill(Color.benah.bgSurface).padding(-2)
    }
}

/// Four people around a dashed circle: the empty Jam'iya picture.
private struct JamiyaCircleArt: View {
    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let r = size * 0.30
            let dot = size * 0.17
            ZStack {
                Circle().fill(Color.benah.jamiyaTint)
                Circle()
                    .strokeBorder(Color.benah.jamiya, style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                    .frame(width: r * 2, height: r * 2)
                ForEach(0..<4, id: \.self) { i in
                    let angle = Double(i) * .pi / 2 - .pi / 2
                    Circle()
                        .fill(i == 0 ? Color.benah.jamiya : Color.benah.jamiyaTint)
                        .overlay {
                            BenahIconView(.user, size: dot * 0.5)
                                .foregroundStyle(i == 0 ? Color.white : Color.benah.jamiya)
                        }
                        .frame(width: dot, height: dot)
                        .offset(x: cos(angle) * r, y: sin(angle) * r)
                }
            }
            .frame(width: size, height: size)
        }
    }
}
