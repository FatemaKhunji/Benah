// QattahHomeView.swift
// Task Q1 (Ghufran Shehab). Figma: "QattahHome" and "QattahHome-NewAccountEmpty".
//
// 📘 MVVM: this view only draws `viewModel.state` and opens screens.
// The sorting into sections happens in QattahHomeViewModel.

import SwiftUI

struct QattahHomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: QattahHomeViewModel?
    @State private var showNewQattah = false
    /// The type picked in the sheet, opened as a page once the sheet has closed.
    @State private var chosenKind: Qattah.Kind?
    /// The setup page being shown (a normal page in this tab, not inside the sheet).
    @State private var newKind: Qattah.Kind?
    /// Set when a notification is tapped: opens that Qattah straight away.
    @State private var openQattahId: String?
    /// The finished Qattahs about to be removed, while the confirmation is showing.
    @State private var toRemove: [Qattah] = []
    /// Press and hold a finished card: pick several to remove at once.
    @State private var isSelecting = false
    @State private var selectedIds: Set<String> = []
    @State private var filter = QattahHomeSections.Filter.all
    /// The card tapped.
    @State private var openQattah: Qattah?
    @State private var showInvitations = false
    /// The circles on a card were tapped: everyone in it, in a sheet.
    @State private var showPeopleOf: Qattah?
    /// The account the list belongs to.
    @State private var viewModelUserId: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                RestrictedBanner()
                PausedBanner(module: .qattah)
                if let viewModel {
                    LoadStateView(viewModel.state) { sections in
                        list(sections.only(filter))
                    } empty: {
                        EmptyStateView(icon: .qattah, module: .qattah,
                                       title: "Nothing to split yet",
                                       message: "Split a bill or collect money for a shared cost. You can scan the receipt too.",
                                       primary: ("Start a Qattah", {
                                           // Restricted or paused: the note above explains why nothing opens.
                                           if !session.isLimited && !FeatureFlags.shared.isPaused(.qattah) { showNewQattah = true }
                                       }))
                    } loading: {
                        QattahHomeSkeleton()
                    }
                } else {
                    QattahHomeSkeleton()
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s12)
            .padding(.bottom, 110) // room for the floating tab bar
            .frame(maxWidth: 700) // stays readable on iPad
            .frame(maxWidth: .infinity)
        }
        .scrollsToTopOnReselect()
        .fixedTabHeader { header.frame(maxWidth: 660) }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openQattah) { qattah in
            QattahDetailView(qattahId: qattah.id, title: qattah.title)
        }
        // Opened from a notification (device banner or the in-app list).
        .navigationDestination(item: $openQattahId) { id in
            QattahDetailView(qattahId: id, title: "Qattah")
        }
        .onChange(of: NotificationRouter.shared.pendingQattahId, initial: true) { _, id in
            guard let id else { return }
            openQattahId = id
            NotificationRouter.shared.pendingQattahId = nil
        }
        // Slides up from the bottom; the chosen type then opens as a normal page.
        // Opening the page waits until the sheet is gone, or the push can be lost.
        .sheet(isPresented: $showNewQattah, onDismiss: {
            newKind = chosenKind
            chosenKind = nil
        }) {
            NewQattahTypeSheet { chosenKind = $0 }
        }
        .sheet(isPresented: $showInvitations) {
            InvitationsSheet(qattahs: viewModel?.invitations ?? [], showsModule: false) { MemberNames.shared.name($0) }
        }
        .sheet(item: $showPeopleOf) { QattahPeopleSheet(qattah: $0) }
        // The chosen type's setup, as a normal page (Back returns to the Qattah home).
        .navigationDestination(item: $newKind) { kind in
            // Created: back to the Qattah home, where the new one is listed.
            QattahSetupView(kind: kind) { newKind = nil }
        }
        .alert(removeTitle,
               isPresented: Binding(get: { !toRemove.isEmpty }, set: { if !$0 { toRemove = [] } })) {
            Button("Delete", role: .destructive) {
                let items = toRemove
                Task { await remove(items) }
            }
            Button("Keep", role: .cancel) { toRemove = [] }
        } message: {
            Text("They go from your list only. Everyone else still sees them, and the payments stay in your history.")
        }
        .trackScreen("Qattah")
        // Keeps the same list when you come back to the tab (no loading again);
        // a new one only for a different account.
        .task(id: session.userId) {
            if viewModel == nil || viewModelUserId != session.userId {
                viewModel = QattahHomeViewModel(session: session)
                viewModelUserId = session.userId
            }
            await viewModel?.start()
        }
    }

    /// The "+" shows once there are Qattahs to list (not while loading or empty).
    private var showsPlus: Bool {
        if case .loaded = viewModel?.state { return true }
        return false
    }

    /// Same header as the Lammah and Jam'iya tabs.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text("Share costs and collect together")
                .benahFont(.overline)
                .foregroundStyle(Color.benah.qattah)
            HStack(alignment: .center) {
                Text("Qattah")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Same envelope as the Lammah and Jam'iya tabs.
                InvitationsButton(count: viewModel?.invitations.count ?? 0,
                                  tint: Color.benah.qattah, fill: Color.benah.qattahTint) { showInvitations = true }
                // Hidden while the empty screen shows its big "Start a Qattah" button.
                if showsPlus {
                    Button { showNewQattah = true } label: {
                        BenahIconView(.plus, size: 18)
                            .foregroundStyle(Color.benah.qattah)
                            .frame(width: 36, height: 36)
                            .background(Color.benah.qattahTint, in: Circle())
                            .frame(width: 44, height: 44) // bigger tap area
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isLimited || FeatureFlags.shared.isPaused(.qattah))
                    .opacity(session.isLimited || FeatureFlags.shared.isPaused(.qattah) ? 0.4 : 1)
                    .accessibilityLabel("New Qattah")
                }
            }
            .frame(minHeight: 44) // the title stays put when the + appears
        }
    }

    /// While selecting, on the "Completed" line: how many, delete, and X to stop.
    private var selectionControls: some View {
        HStack(spacing: Space.s12) {
            Text("\(selectedIds.count) selected")
                .benahFont(.captionStrong)
                .foregroundStyle(Color.benah.textSecondary)
            Button {
                toRemove = finishedQattahs.filter { selectedIds.contains($0.id) }
            } label: {
                BenahIconView(.trash, size: 18)
                    .foregroundStyle(selectedIds.isEmpty ? Color.benah.textTertiary : Color.benah.danger)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(selectedIds.isEmpty)
            .accessibilityLabel("Delete selected")
            Button { stopSelecting() } label: {
                BenahIconView(.close, size: 16)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop selecting")
        }
    }

    private var removeTitle: String {
        toRemove.count == 1 ? "Delete \(toRemove[0].title)?" : "Delete \(toRemove.count) Qattahs?"
    }

    /// The finished Qattahs on screen (the only ones that can be removed).
    private var finishedQattahs: [Qattah] {
        guard case .loaded(let sections) = viewModel?.state else { return [] }
        return sections.only(filter).completed.map(\.qattah)
    }

    private func tap(_ row: QattahRow) {
        if isSelecting {
            guard row.isFinished else { return }
            if selectedIds.contains(row.id) { selectedIds.remove(row.id) } else { selectedIds.insert(row.id) }
        } else {
            openQattah = row.qattah
        }
    }

    /// Press and hold a finished card: start picking, with this one already ticked.
    private func longPress(_ row: QattahRow) {
        guard row.isFinished, !isSelecting else { return }
        withAnimation(.snappy) {
            isSelecting = true
            selectedIds = [row.id]
        }
    }

    private func stopSelecting() {
        withAnimation(.snappy) {
            isSelecting = false
            selectedIds = []
        }
    }

    private func remove(_ items: [Qattah]) async {
        toRemove = []
        stopSelecting()
        do {
            for qattah in items { try await viewModel?.hide(qattah) }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private struct CardGroup: Identifiable {
        let title: String
        let rows: [QattahRow]
        var id: String { title }
    }

    private func list(_ sections: QattahHomeSections) -> some View {
        let all = [
            CardGroup(title: "Needs your action", rows: sections.needsAction),
            CardGroup(title: "You organise", rows: sections.organise),
            CardGroup(title: "You take part in", rows: sections.takePart),
            CardGroup(title: "Completed", rows: sections.completed),
        ]
        let groups = all.filter { !$0.rows.isEmpty }
        return VStack(alignment: .leading, spacing: Space.s16) {
            // The filter button sits on the first section, wherever that is.
            ForEach(groups) { group in
                section(group.title, rows: group.rows, selectable: group.title == "Completed",
                        showsFilter: group.title == groups.first?.title)
            }
            if groups.isEmpty {
                HStack {
                    Text("No \(filter.rawValue.lowercased()) yet")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    filterMenu
                }
                .padding(.top, Space.s8)
            }
        }
        .onChange(of: filter) { stopSelecting() }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Show", selection: $filter) {
                ForEach(QattahHomeSections.Filter.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            BenahIconView(.sliders, size: 18)
                .foregroundStyle(Color.benah.qattah)
                .frame(width: 36, height: 36)
                .background(Color.benah.qattahTint, in: Circle())
                // A dot while some Qattahs are filtered out, like the Jam'iya tab.
                .overlay(alignment: .topTrailing) {
                    if filter != .all {
                        Circle().fill(Color.benah.qattah)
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

    /// A titled list of cards, like the Lammah and Jam'iya tabs. Hidden when empty.
    @ViewBuilder
    private func section(_ title: String, rows: [QattahRow], selectable: Bool, showsFilter: Bool) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack {
                    Text(title)
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if selectable && isSelecting { selectionControls } else if showsFilter { filterMenu }
                }
                .frame(minHeight: 36)
                ForEach(rows) { row in
                    // Tap opens it; swipe left removes it; press and hold picks several.
                    // (Plain gestures, like the Lammah tab: a NavigationLink took the drag.)
                    SwipeActionsRow(actions: isSelecting ? [] : swipeActions(for: row), style: .square) {
                        QattahCard(row: row, selection: selectionState(of: row)) {
                            if isSelecting { tap(row) } else { showPeopleOf = row.qattah }
                        }
                            .onTapGesture { tap(row) }
                            .onLongPressGesture(minimumDuration: 0.4) { longPress(row) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Select to remove") { longPress(row) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                }
            }
            .padding(.top, Space.s8)
        }
    }

    /// Finished Qattahs can be swiped away (host and members alike).
    private func swipeActions(for row: QattahRow) -> [SwipeAction] {
        guard row.isFinished else { return [] }
        return [SwipeAction(title: "Delete", icon: .trash, tint: Color.benah.danger) {
            toRemove = [row.qattah]
        }]
    }

    /// nil = not selecting (or this card can't be removed).
    private func selectionState(of row: QattahRow) -> Bool? {
        guard isSelecting, row.isFinished else { return nil }
        return selectedIds.contains(row.id)
    }
}

/// One Qattah card: icon, title and type, with the money on the right; the bar; then the
/// people (tap them to see everyone) and one pill. The arrow is centred at the end.
struct QattahCard: View {
    let row: QattahRow
    /// While picking several to remove: ticked or not. nil = no circle.
    var selection: Bool? = nil
    /// The circles were tapped.
    var onPeople: () -> Void = {}

    private var qattah: Qattah { row.qattah }
    private var isLinked: Bool { qattah.linkedLammahId != nil }

    var body: some View {
        HStack(spacing: Space.s12) {
            if let selection {
                Image(systemName: selection ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(selection ? Color.benah.danger : Color.benah.textTertiary)
                    .accessibilityLabel(selection ? "Selected" : "Not selected")
            }
            VStack(alignment: .leading, spacing: Space.s12) {
                titleAndMoney
                // Nothing to pay yet: what to do, on its own line.
                if row.amount == nil {
                    Text(row.note)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                // Finished cards stay short.
                if !row.isFinished, let percent = qattah.fundedPercent {
                    QattahBar(percent: percent)
                }
                HStack(spacing: Space.s8) {
                    PeopleCircles(ids: qattah.peopleCounted)
                        // Opens the list; the rest of the card opens the Qattah.
                        .contentShape(Rectangle().inset(by: -8)) // easier to tap
                        .onTapGesture(perform: onPeople)
                    Spacer(minLength: Space.s4)
                    pill
                }
            }
            if selection == nil {
                BenahIconView(.chevron, size: 14)
                    .foregroundStyle(Color.benah.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .benahCard()
        .opacity(row.isFinished && selection != true ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Show participants", onPeople)
    }

    private var titleAndMoney: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(isLinked ? .link : qattah.kind.icon, size: 22)
                .foregroundStyle(isLinked ? Color.benah.lammah : Color.benah.qattah)
                .frame(width: 44, height: 44)
                .background(isLinked ? Color.benah.lammahTint : Color.benah.qattahTint,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(qattah.title)
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(qattah.kind.title)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: Space.s4)
            if let amount = row.amount {
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                        Text("BHD")
                            .benahFont(.captionStrong)
                        Text(amount.replacingOccurrences(of: "BHD ", with: ""))
                            .benahFont(.title2)
                    }
                    .foregroundStyle(Color.benah.textPrimary)
                    Text(row.note)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .lineLimit(1)
                .fixedSize() // a long title is cut, never the money
            }
        }
    }

    /// What needs you or how it ended; otherwise how much is in.
    @ViewBuilder
    private var pill: some View {
        if let percent = qattah.fundedPercent, showsPercent {
            StatusBadge("\(percent)%", tone: .qattah, showsDot: false)
                .fixedSize()
        } else if let badge = row.badge {
            StatusBadge(badge.text, tone: badge.tone)
                .fixedSize()
        }
    }

    private var showsPercent: Bool {
        guard !row.isFinished else { return false }
        switch row.badge {
        case nil, .open: return true
        // Giving to a collection is voluntary, so the goal matters more than my own part.
        case .paid, .notYet: return qattah.isCollection
        default: return false
        }
    }
}

extension QattahRow.Badge {
    var text: String {
        switch self {
        case .actionNeeded: "Action needed"
        case .sent: "Sent"
        case .toCheck: "To check"
        case .unpaid: "Unpaid"
        case .paid: "Paid"
        case .notYet: "Not paid yet"
        case .open: "Open"
        case .voteNow: "Vote now"
        case .voting: "Voting"
        case .closed: "Closed"
        case .finalised: "Finalised"
        }
    }

    var tone: BadgeTone {
        switch self {
        case .actionNeeded, .voteNow, .toCheck, .unpaid: .warning
        case .sent: .info
        case .paid, .open: .success
        case .notYet: .neutral
        case .voting: .info
        case .closed, .finalised: .neutral
        }
    }
}
