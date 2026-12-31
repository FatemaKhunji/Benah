// QattahHomeView.swift
// Task Q1 (Ghufran Shehab). Figma: "QattahHome" and "QattahHome-NewAccountEmpty".
//
// 📘 MVVM: this view only draws `viewModel.state` and opens screens.
// The sorting into sections happens in QattahHomeViewModel.

import SwiftUI

struct QattahHomeView: View {
    @Environment(AppSession.self) private var session
    @State private var viewModel: QattahHomeViewModel?
    @State private var showNewQattah = false
    @State private var showJoinWithCode = false
    /// True until the join sheet is completely gone: opening a page before that can be lost.
    @State private var joinSheetIsUp = false
    /// The type picked in the sheet, opened as a page once the sheet has closed.
    @State private var chosenKind: Qattah.Kind?
    /// The setup page being shown (a normal page in this tab, not inside the sheet).
    @State private var newKind: Qattah.Kind?
    /// Set when a notification is tapped: opens that Qattah straight away.
    @State private var openQattahId: String?
    /// The finished ones, on their own page.
    @State private var showCompleted = false
    @State private var filter = QattahHomeSections.Filter.all
    /// The card tapped.
    @State private var openQattah: Qattah?
    @State private var showInvitations = false
    /// The circles on a card were tapped: everyone in it, in a sheet.
    @State private var showPeopleOf: Qattah?
    /// The account the list belongs to.
    @State private var viewModelUserId: String?

    /// Restricted, or an admin paused creating Qattahs for me: the buttons look greyed out.
    private var cantCreate: Bool { session.isLimited || FeatureFlags.shared.blocks(.qattah, .create) }
    /// The same for joining one with a code.
    private var cantJoin: Bool { session.isLimited || FeatureFlags.shared.blocks(.qattah, .join) }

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
                                           if !cantCreate { showNewQattah = true }
                                       }),
                                       secondary: ("Join with a code", {
                                           if !cantJoin { openJoinWithCode() }
                                       }),
                                       primaryDisabled: cantCreate)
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
        .navigationDestination(isPresented: $showCompleted) {
            if let viewModel { CompletedQattahsView(viewModel: viewModel, filter: filter) }
        }
        // Opened from a notification (device banner or the in-app list).
        .navigationDestination(item: $openQattahId) { id in
            QattahDetailView(qattahId: id, title: "Qattah")
        }
        .onChange(of: NotificationRouter.shared.pendingQattahId, initial: true) { openPending() }
        // Slides up from the bottom; the chosen type then opens as a normal page.
        // Opening the page waits until the sheet is gone, or the push can be lost.
        .sheet(isPresented: $showNewQattah, onDismiss: {
            newKind = chosenKind
            chosenKind = nil
        }) {
            NewQattahTypeSheet { chosenKind = $0 }
        }
        .sheet(isPresented: $showJoinWithCode, onDismiss: {
            joinSheetIsUp = false
            openPending() // the Qattah just joined
        }) {
            JoinWithCodeFlow()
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

    private func openJoinWithCode() {
        joinSheetIsUp = true
        showJoinWithCode = true
    }

    /// Opens the Qattah a notification or a join code asked for.
    private func openPending() {
        guard !joinSheetIsUp, let id = NotificationRouter.shared.pendingQattahId else { return }
        showCompleted = false
        openQattahId = id
        NotificationRouter.shared.pendingQattahId = nil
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
                    Menu {
                        Button { showNewQattah = true } label: { Label("Create Qattah", systemImage: "plus") }
                            .disabled(cantCreate)
                        Button { openJoinWithCode() } label: { Label("Join with a code", systemImage: "person.badge.plus") }
                            .disabled(cantJoin)
                    } label: {
                        BenahIconView(.plus, size: 18)
                            .foregroundStyle(Color.benah.qattah)
                            .frame(width: 36, height: 36)
                            .background(Color.benah.qattahTint, in: Circle())
                            .frame(width: 44, height: 44) // bigger tap area
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(cantCreate && cantJoin)
                    .opacity(cantCreate && cantJoin ? 0.4 : 1)
                    .accessibilityLabel("Create or join a Qattah")
                }
            }
            .frame(minHeight: 44) // the title stays put when the + appears
        }
    }

    private struct CardGroup: Identifiable {
        let title: String
        let rows: [QattahRow]
        var id: String { title }
    }

    private func list(_ sections: QattahHomeSections) -> some View {
        let all = [
            CardGroup(title: "You organise", rows: sections.organise),
            CardGroup(title: "You take part in", rows: sections.takePart),
        ]
        let groups = all.filter { !$0.rows.isEmpty }
        return VStack(alignment: .leading, spacing: Space.s16) {
            // The filter button sits on the first section, wherever that is.
            ForEach(groups) { group in
                section(group.title, rows: group.rows, showsFilter: group.title == groups.first?.title)
            }
            if groups.isEmpty {
                HStack {
                    Text("No ongoing \(filter == .all ? "Qattahs" : filter.rawValue.lowercased())")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    filterMenu
                }
                .padding(.top, Space.s8)
            }
            if !sections.completed.isEmpty {
                CompletedJamiyasRow(count: sections.completed.count, hint: "Opens your completed Qattahs") { showCompleted = true }
                    .padding(.top, Space.s8)
            }
        }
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
                // Tinted, with a dot, only while some Qattahs are filtered out.
                .background(filter == .all ? Color.clear : Color.benah.qattahTint, in: Circle())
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

    /// A titled list of cards, like the Lammah and Jam'iya tabs.
    private func section(_ title: String, rows: [QattahRow], showsFilter: Bool) -> some View {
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
            ForEach(rows) { row in
                QattahCard(row: row) { showPeopleOf = row.qattah }
                    .onTapGesture { openQattah = row.qattah }
                    .accessibilityAddTraits(.isButton)
            }
        }
        .padding(.top, Space.s8)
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
                    .foregroundStyle(selection ? Color.benah.qattah : Color.benah.textTertiary)
                    .accessibilityHidden(true) // said by the card itself
            }
            VStack(alignment: .leading, spacing: Space.s12) {
                titleAndMoney
                // Finished cards stay short.
                if !row.isFinished, let percent = qattah.fundedPercent {
                    HStack(spacing: Space.s8) {
                        QattahBar(percent: percent)
                        // A target's badge says if I gave something, so its percent is here.
                        if qattah.isCollection {
                            Text("\(percent)%")
                                .benahFont(.captionStrong)
                                .foregroundStyle(Color.benah.qattah)
                                .fixedSize()
                        }
                    }
                }
                // Side by side; with very large text the badge goes under the circles.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s8) {
                        people
                        Spacer(minLength: Space.s4)
                        pill
                    }
                    VStack(alignment: .leading, spacing: Space.s8) {
                        people
                        pill
                    }
                }
            }
            if selection == nil {
                BenahIconView(.chevron, size: 14)
                    .foregroundStyle(Color.benah.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .benahCard()
        .overlay {
            if selection == true {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(Color.benah.qattah.opacity(0.6), lineWidth: 1.5)
            }
        }
        // Finished ones are dimmed, but not while picking: they'd look like they can't be picked.
        .opacity(row.isFinished && selection == nil ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selection == true ? .isSelected : [])
        .accessibilityActions {
            if selection == nil { Button("Show participants", action: onPeople) }
        }
    }

    private var people: some View {
        PeopleCircles(ids: qattah.everyone)
            // Opens the list; the rest of the card opens the Qattah.
            .contentShape(Rectangle().inset(by: -8)) // easier to tap
            .onTapGesture(perform: onPeople)
    }

    private var titleAndMoney: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(isLinked ? .link : qattah.kind.icon, size: 22)
                .foregroundStyle(isLinked ? Color.benah.lammah : Color.benah.qattah)
                .frame(width: 44, height: 44)
                .background(isLinked ? Color.benah.lammahTint : Color.benah.qattahTint,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(qattah.title)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    MuteMark(groupId: qattah.id, style: .title3,
                             color: isLinked ? Module.lammah.muteMarkColor : Module.qattah.muteMarkColor)
                }
                Text(qattah.kind.title)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: Space.s4)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                    Text("BHD")
                        .benahFont(.captionStrong)
                    Text(row.amount.replacingOccurrences(of: "BHD ", with: ""))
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

    /// My payment, or payments to check; otherwise how much is in.
    @ViewBuilder
    private var pill: some View {
        if let badge = row.badge {
            StatusBadge(badge.text, tone: badge.tone)
                .fixedSize()
        } else if !row.isFinished, let percent = qattah.fundedPercent {
            StatusBadge("\(percent)%", tone: .qattah, showsDot: false)
                .fixedSize()
        }
    }
}

extension QattahRow.Badge {
    var text: String {
        switch self {
        case .sent: "Sent"
        case .toCheck: "To check"
        case .unpaid: "Unpaid"
        case .paid: "Paid"
        case .contributed: "Contributed"
        case .notContributed: "Not yet contributed"
        case .voteNow: "Vote now"
        case .voting: "Voting"
        }
    }

    var tone: BadgeTone {
        switch self {
        case .voteNow, .toCheck, .unpaid, .notContributed: .warning
        case .sent: .info
        case .paid, .contributed: .success
        case .voting: .info
        }
    }
}
