// JamiyaHomeView.swift
// Figma: JamiyaList_FatimaAlrafaei_202406461, JamiyaList-NewAccountEmpty_FatimaAlrafaei_202406461
// Task: J1 · Jam'iya list
//
// The Jam'iya tab: title with a + to create, then my Jam'iyas as a stack of cards (JamiyaCards.swift),
// and the finished ones behind one row below it (CompletedJamiyasView).
// "Join with a code" is in the + menu (any module's code works there).

import SwiftUI

struct JamiyaHomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    /// Swap requests of the Jam'iyas where a swap is possible. The cards don't wait for them.
    @State private var swaps: [String: [SwapRequest]] = [:]
    @State private var showCompleted = false
    @State private var pull = JamiyaStackPull()
    /// The order of the cards while a Jam'iya is open: the card has to come back to its own place.
    @State private var held: [String]?
    private static let reorder = Animation.spring(duration: 0.5, bounce: 0.08)

    private var myId: String? { session.currentUser?.id }
    private var names: MemberNames { MemberNames.shared }

    // Same grouping as Home (Jamiya.listGroup), so both screens always agree.
    private var invitations: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .invitation } }
    private var waiting: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .waiting } }
    private var active: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .active } }
    private var completed: [Jamiya] { jamiyas.filter { $0.listGroup(for: myId) == .completed } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s12) {
                banners
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { wallet?.noteBanners($0) }

                if let loadError {
                    ErrorStateView(message: loadError) {
                        self.loadError = nil
                        hasLoaded = false
                        reloadToken += 1
                    }
                    .padding(.top, Space.s24)
                } else if hasLoaded && waiting.isEmpty && active.isEmpty && completed.isEmpty {
                    emptyState
                } else if !hasLoaded {
                    listSkeleton
                }

                // Invitations: the envelope button beside + (also on Home and in notifications).
                cards
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, joined.isEmpty ? Space.s12 : 0) // the filter's row above has its own space
            .padding(.bottom, 110) // room for the floating tab bar
        }
        .scrollsToTopOnReselect()
        // Past the top: the cards spread with the finger.
        .onScrollGeometryChange(for: CGFloat.self) { max(0, -($0.contentOffset.y + $0.contentInsets.top)) }
            action: { _, distance in pull.distance = distance }
        // Stays in place with the filter, so only the cards move, under it.
        .fixedTabHeader {
            fixedHeader.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { wallet?.noteHeader($0) }
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openJamiyaId) { id in
            JamiyaDetailView(jamiyaId: id, known: jamiyas.first { $0.id == id }) { latest in
                // This list isn't listening while a Jam'iya is open.
                if let place = jamiyas.firstIndex(where: { $0.id == latest.id }) { jamiyas[place] = latest }
                wallet?.update(latest)
            }
                .walletBackButton(id) { openJamiyaId = nil }
        }
        .navigationDestination(isPresented: $showCompleted) { CompletedJamiyasView(jamiyas: finished, myId: myId ?? "") }
        // Slid back, left, or another Jam'iya opened from a notification: nothing to fold back into the stack.
        .onChange(of: openJamiyaId) { _, id in wallet?.pageChanged(to: id) }
        .onChange(of: holdsOrder) { _, holds in
            if holds {
                if held == nil { held = shown.map(\.id) }
            } else {
                // Back on the cards: now what needs me moves to the front.
                withAnimation(reduceMotion ? nil : Self.reorder) { held = nil }
            }
        }
        .sheet(isPresented: $showJoinWithCode) { JoinWithCodeFlow() }
        .sheet(isPresented: $showInvitations) {
            InvitationsSheet(jamiyas: invitations) { names.name($0) }
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow { newId in openJamiyaId = newId }
        }

        .task(id: "\(myId ?? "")-\(reloadToken)") { await listen() }
        .task(id: swappable) { await listenSwaps() }
        // Opened from a notification (device banner or the in-app list).
        .onChange(of: NotificationRouter.shared.pendingJamiyaId, initial: true) { _, id in
            guard let id else { return }
            showCompleted = false
            openJamiyaId = id
            NotificationRouter.shared.pendingJamiyaId = nil
        }
    }

    // MARK: - Header

    /// The title and the filter. The filter's icon is exactly where Qattah has it.
    private var fixedHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !joined.isEmpty {
                filterRow
                    .padding(.top, Space.s24)
                    // The header's soft edge ends where the first card starts.
                    .padding(.bottom, -Space.s4)
            }
        }
        .fixedSize(horizontal: false, vertical: true) // large text: every line shows
    }

    private var filterRow: some View {
        HStack {
            if filter != .all && shown.isEmpty {
                Text(filter.emptyText)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
            filterMenu
        }
        .frame(minHeight: 36)
    }

    /// Small coloured caption, big title, round purple buttons (Lammah has the same header).
    private var header: some View {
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
                InvitationsButton(count: invitations.count, tint: Color.benah.jamiya, fill: Color.benah.jamiyaTint) { showInvitations = true }
                Menu {
                    // Each one greyed out on its own when an admin paused it for me (30 Dec, Sarah).
                    Button { showCreate = true } label: { Label("Create a Jam'iya", systemImage: "plus") }
                        .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.jamiya, .create))
                    Button { showJoinWithCode = true } label: { Label("Join with a code", systemImage: "person.badge.plus") }
                        .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.blocks(.jamiya, .join))
                } label: {
                    BenahIconView(.plus, size: 18)
                        .foregroundStyle(Color.benah.jamiya)
                        .frame(width: 36, height: 36)
                        .background(Color.benah.jamiyaTint, in: Circle())
                        .frame(width: 44, height: 44) // bigger tap area
                        .contentShape(Rectangle())
                }
                .disabled(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.jamiya))
                .opacity(session.currentUser?.isLimited == true || FeatureFlags.shared.isPaused(.jamiya) ? 0.4 : 1)
                .accessibilityLabel("Create or join a Jam'iya")
            }
        }
    }

    /// Usually empty. They scroll with the cards, a little below the filter.
    private var banners: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Group {
                RestrictedBanner()
                PausedBanner(module: .jamiya)
            }
            .padding(.top, joined.isEmpty ? 0 : Space.s12)
        }
    }

    // MARK: - Cards

    private var swappable: [String] { (waiting + active).filter { $0.canHaveSwaps(myId ?? "") }.map(\.id).sorted() }

    private func listenSwaps() async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        await withTaskGroup(of: Void.self) { group in
            for id in swappable {
                group.addTask { @MainActor in
                    do {
                        for try await items in service.watchSwaps(id) where swaps[id] != items { swaps[id] = items }
                    } catch {} // no tag, everything else still works
                }
            }
        }
    }

    /// Every Jam'iya I'm in, without the invitations.
    private var joined: [Jamiya] { waiting + active + completed }
    /// Finished with nothing left for me: in the Completed row, not in the stack.
    private var putAway: [Jamiya] { completed.filter { $0.isPutAway(for: myId ?? "") } }

    /// In the Completed row now. A card that was in the stack when a Jam'iya opened stays there until I'm back.
    private var finished: [Jamiya] {
        putAway.filter { held?.contains($0.id) != true }
    }

    /// The cards, most important first: that one is in front.
    private var shown: [Jamiya] {
        let me = myId ?? "", all = joined
        let away = filter == .all ? Set(putAway.map(\.id)) : []
        let live = all.filter { !away.contains($0.id) && filter.keeps($0, for: me, swaps: swaps[$0.id] ?? []) }
            .inCardOrder(for: me, swaps: swaps)
        guard let held else { return live }
        return held.compactMap { id in all.first { $0.id == id } } + live.filter { !held.contains($0.id) }
    }

    /// A Jam'iya is open, or a card is still moving.
    private var holdsOrder: Bool { openJamiyaId != nil || wallet.map { $0.phase != .idle } == true }

    @ViewBuilder private var cards: some View {
        let items = shown
        if !items.isEmpty {
            JamiyaCardStack(jamiyas: items, myId: myId ?? "", swaps: swaps, pull: pull,
                            onFrame: { wallet?.note($0.id, $1) }) { open($0, from: items) }
                .animation(reduceMotion ? nil : Self.reorder, value: items.map(\.id))
        }
        // Always there, also with 0.
        if hasLoaded && loadError == nil {
            completedRow
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { wallet?.noteFooter($0) }
                .padding(.top, items.isEmpty ? 0 : Space.s4)
        }
    }

    private var completedRow: some View {
        CompletedJamiyasRow(count: finished.count) { showCompleted = true }
    }

    /// Like Apple Wallet: the card glides to the top and becomes the page. (iPad: a normal page.)
    private func open(_ jamiya: Jamiya, from items: [Jamiya]) {
        held = items.map(\.id)
        guard let wallet else { return openJamiyaId = jamiya.id }
        wallet.open(jamiya, in: items, myId: myId ?? "", swaps: swaps, pull: pull, reduceMotion: reduceMotion,
                    header: AnyView(fixedHeader), banners: AnyView(banners),
                    footer: AnyView(completedRow)) {
            openJamiyaId = jamiya.id
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter) {
                ForEach(JamiyaFilter.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            BenahIconView(.sliders, size: 18)
                .foregroundStyle(Color.benah.jamiya)
                .frame(width: 36, height: 36)
                // Tinted, with a dot, only while some Jam'iyas are filtered out.
                .background(filter == .all ? Color.clear : Color.benah.jamiyaTint, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if filter != .all {
                        Circle().fill(Color.benah.jamiya)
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

    /// Grey placeholder cards while the list loads (instead of a spinner).
    private var listSkeleton: some View {
        VStack(spacing: Space.s12) {
            ForEach(0..<3, id: \.self) { _ in
                SkeletonBlock(height: 110, cornerRadius: Radius.lg)
            }
        }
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
                // Hosts (for invitations), and who receives this round (on the front card).
                await names.load(items.map(\.hostId) + items.compactMap { $0.recipient(ofRound: $0.currentRound) }, from: session.store)
                if let me = session.currentUser {
                    let service = JamiyaService(store: session.store, me: me)
                    for jamiya in items where jamiya.isDueToStart { await service.autoStartIfDue(jamiya.id) }
                }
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
