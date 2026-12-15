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
    /// The type picked in the sheet, opened as a page once the sheet has closed.
    @State private var chosenKind: Qattah.Kind?
    /// The setup page being shown (a normal page in this tab, not inside the sheet).
    @State private var newKind: Qattah.Kind?
    /// Set when a notification is tapped: opens that Qattah straight away.
    @State private var openQattahId: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                header
                if let viewModel {
                    LoadStateView(viewModel.state) { sections in
                        VStack(alignment: .leading, spacing: Space.s24) {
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
                            SkeletonBlock(height: 52, cornerRadius: 16)
                            SkeletonBlock(height: 150, cornerRadius: Radius.lg)
                            SkeletonBlock(height: 150, cornerRadius: Radius.lg)
                        }
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 120) // room for the floating tab bar
            .frame(maxWidth: 700)  // stays readable on iPad
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: Qattah.self) { qattah in
            if qattah.kind == .itemised {
                // Receipt bills are tasks R1–R4 (Fatima Ahmed).
                ComingSoonView(title: qattah.title, module: .qattah, note: qattah.kind.taskNote)
            } else {
                QattahDetailView(qattahId: qattah.id, title: qattah.title)
            }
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
            if kind == .itemised {
                // Receipt scanning is tasks R1–R4.
                ComingSoonView(title: kind.title, module: .qattah, note: kind.taskNote)
            } else {
                // Created: back to the Qattah home, where the new one is listed.
                QattahSetupView(kind: kind) { newKind = nil }
                    .hidesBenahTabBar()
            }
        }
        .trackScreen("Qattah")
        .task(id: session.userId) {
            let model = QattahHomeViewModel(session: session)
            viewModel = model
            await model.start()
        }
    }

    /// The "+" shows once there are Qattahs to list (not while loading or empty).
    private var showsPlus: Bool {
        if case .loaded = viewModel?.state { return true }
        return false
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Share costs and collect together")
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.qattah)
                Text("Qattah")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            // New Qattah: a light blue round "+" with a navy plus in the top-right corner. Hidden while the
            // empty screen shows its big "Start a Qattah" button, so there's only one.
            if showsPlus {
                Button {
                    showNewQattah = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.benah.brandNavyTint))
                }
                .buttonStyle(.plain)
                .disabled(session.isLimited)
                .opacity(session.isLimited ? 0.4 : 1)
                .accessibilityLabel("New Qattah")
            }
        }
        .padding(.top, Space.s8)
    }

    /// One titled card of rows. Hidden when it has no rows.
    @ViewBuilder
    private func section(_ title: LocalizedStringKey, rows: [QattahRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text(title)
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Divider().padding(.leading, 56)
                        }
                        NavigationLink(value: row.qattah) {
                            QattahRowView(row: row)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .benahCard(padding: Space.s16)
            }
        }
    }
}

/// One Qattah in a list: icon, title, short status line, badge and chevron.
struct QattahRowView: View {
    let row: QattahRow

    private var isLinked: Bool { row.qattah.linkedLammahId != nil }

    var body: some View {
        HStack(spacing: Space.s12) {
            BenahIconView(isLinked ? .link : row.qattah.kind.icon, size: 20)
                .foregroundStyle(isLinked ? Color.benah.lammah : Color.benah.qattah)
                .frame(width: 44, height: 44)
                .background(isLinked ? Color.benah.lammahTint : Color.benah.qattahTint,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.qattah.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(row.subtitle)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }

            Spacer(minLength: Space.s8)

            if let badge = row.badge {
                StatusBadge(badge.text, tone: badge.tone)
            }
            BenahIconView(.chevron, size: 14)
                .foregroundStyle(Color.benah.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.s8)
        .opacity(row.isDimmed ? 0.5 : 1)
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
