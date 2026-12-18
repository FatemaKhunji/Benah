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
    /// The finished Qattah swiped away, while the confirmation is showing.
    @State private var qattahToRemove: Qattah?
    /// The card tapped.
    @State private var openQattah: Qattah?
    /// The account the list belongs to.
    @State private var viewModelUserId: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                if let viewModel {
                    LoadStateView(viewModel.state) { sections in
                        VStack(alignment: .leading, spacing: Space.s16) {
                            section("Needs your action", rows: sections.needsAction)
                            section("You organise", rows: sections.organise)
                            section("You take part in", rows: sections.takePart)
                            section("Completed", rows: sections.completed)
                        }
                    } empty: {
                        EmptyStateView(icon: .qattah, module: .qattah,
                                       title: "Nothing to split yet",
                                       message: "Split a bill or collect money for a shared cost. Scanning a receipt makes it quick.",
                                       primary: ("Start a Qattah", { showNewQattah = true }))
                    } loading: {
                        VStack(spacing: Space.s12) {
                            ForEach(0..<3, id: \.self) { _ in
                                SkeletonBlock(height: 110, cornerRadius: Radius.lg)
                            }
                        }
                        .padding(.top, Space.s8)
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 110) // room for the floating tab bar
        }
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
        // The chosen type's setup, as a normal page (Back returns to the Qattah home).
        .navigationDestination(item: $newKind) { kind in
            // Created: back to the Qattah home, where the new one is listed.
            QattahSetupView(kind: kind) { newKind = nil }
                .hidesBenahTabBar()
        }
        .alert("Remove \(qattahToRemove?.title ?? "this Qattah")?",
               isPresented: Binding(get: { qattahToRemove != nil }, set: { if !$0 { qattahToRemove = nil } })) {
            Button("Remove", role: .destructive) {
                if let qattah = qattahToRemove { Task { await remove(qattah) } }
            }
            Button("Keep it", role: .cancel) { qattahToRemove = nil }
        } message: {
            Text("It goes from your list only. Everyone else still sees it, and its payments stay in your history.")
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
                // Hidden while the empty screen shows its big "Start a Qattah" button.
                if showsPlus {
                    Button { showNewQattah = true } label: {
                        BenahIconView(.plus, size: 18)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 36, height: 36)
                            .background(Color.benah.brandNavyTint, in: Circle())
                            .frame(width: 44, height: 44) // bigger tap area
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isLimited)
                    .opacity(session.isLimited ? 0.4 : 1)
                    .accessibilityLabel("New Qattah")
                }
            }
        }
        .padding(.top, Space.s16)
    }

    private func remove(_ qattah: Qattah) async {
        qattahToRemove = nil
        do {
            try await viewModel?.hide(qattah)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// A titled list of cards, like the Lammah and Jam'iya tabs. Hidden when empty.
    @ViewBuilder
    private func section(_ title: LocalizedStringKey, rows: [QattahRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text(title)
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(rows) { row in
                    // A plain button (like the Lammah tab): a NavigationLink here takes
                    // the sideways drag, so the swipe never opened.
                    SwipeActionsRow(actions: swipeActions(for: row)) {
                        Button { openQattah = row.qattah } label: { QattahCard(row: row) }
                            .buttonStyle(.plain)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                    // Press and hold works too.
                    .contextMenu {
                        if row.isFinished {
                            Button("Remove from my list", systemImage: "trash", role: .destructive) {
                                qattahToRemove = row.qattah
                            }
                        }
                    }
                }
            }
            .padding(.top, Space.s8)
        }
    }

    /// Finished Qattahs can be swiped away (host and members alike).
    private func swipeActions(for row: QattahRow) -> [SwipeAction] {
        guard row.isFinished else { return [] }
        return [SwipeAction(title: "Remove", icon: .trash, tint: Color.benah.danger) {
            qattahToRemove = row.qattah
        }]
    }
}

/// One Qattah card: icon, title, who/what, badge, the money line and (host) a progress bar.
struct QattahCard: View {
    let row: QattahRow

    private var isLinked: Bool { row.qattah.linkedLammahId != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                BenahIconView(isLinked ? .link : row.qattah.kind.icon, size: 22)
                    .foregroundStyle(isLinked ? Color.benah.lammah : Color.benah.qattah)
                    .frame(width: 44, height: 44)
                    .background(isLinked ? Color.benah.lammahTint : Color.benah.qattahTint,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.qattah.title)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                        .lineLimit(1)
                    Text(row.subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Space.s8)
                if let badge = row.badge {
                    StatusBadge(badge.text, tone: badge.tone)
                }
            }

            Text(row.detail)
                .benahFont(.captionStrong)
                .foregroundStyle(Color.benah.textSecondary)

            if let progress = row.progress {
                ProgressView(value: progress)
                    .tint(Color.benah.qattahSolid)
                    .accessibilityHidden(true)
            }
        }
        .benahCard()
        .opacity(row.isFinished ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension QattahRow.Badge {
    var text: String {
        switch self {
        case .actionNeeded: "Action needed"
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
        case .actionNeeded, .voteNow: .warning
        case .unpaid: .danger
        case .paid, .open: .success
        case .notYet: .neutral
        case .voting: .info
        case .closed, .finalised: .neutral
        }
    }
}
