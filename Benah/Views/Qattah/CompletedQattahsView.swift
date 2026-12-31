// CompletedQattahsView.swift
// The finished Qattahs, on their own page. Opened from the Completed row on the Qattah tab,
// like CompletedJamiyasView.
// Tap a card to open it; swipe left to remove it. "Select" (or press and hold) picks several.

import SwiftUI

struct CompletedQattahsView: View {
    let viewModel: QattahHomeViewModel
    /// The tab's filter, so the page shows as many as its row said.
    let filter: QattahHomeSections.Filter

    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var openQattah: Qattah?
    /// The circles on a card were tapped: everyone in it, in a sheet.
    @State private var showPeopleOf: Qattah?
    /// About to be removed, while the confirmation is showing.
    @State private var toRemove: [Qattah] = []
    /// The one card that is slid open.
    @State private var openRow: String?
    /// Picking several to remove at once (Select, or press and hold a card).
    @State private var isSelecting = false
    @State private var selectedIds: Set<String> = []

    private var rows: [QattahRow] {
        guard case .loaded(let sections) = viewModel.state else { return [] }
        return sections.only(filter).completed
    }

    /// The ticked ones that are still here.
    private var picked: [Qattah] { rows.map(\.qattah).filter { selectedIds.contains($0.id) } }

    var body: some View {
        let rows = rows
        ScrollView {
            VStack(spacing: Space.s12) {
                ForEach(rows) { card($0) }
            }
            .padding(Space.s20)
            .frame(maxWidth: 700) // stays readable on iPad
            .frame(maxWidth: .infinity)
            .closesOpenRow($openRow)
        }
        .closesOpenRowOnScroll($openRow)
        .benahScreenBackground()
        .navigationTitle("Completed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Group {
                    if isSelecting {
                        Text("\(picked.count) selected").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    } else {
                        HStack(spacing: Space.s8) {
                            Text("Completed").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                            Text("\(rows.count)").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            if isSelecting {
                ToolbarItem(placement: .topBarLeading) {
                    textButton("Cancel", action: stopSelecting)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            if !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    if isSelecting {
                        let all = picked.count == rows.count
                        textButton(all ? "Deselect all" : "Select all") {
                            animated { selectedIds = all ? [] : Set(rows.map(\.id)) }
                        }
                    } else {
                        textButton("Select") { startSelecting() }
                    }
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        // While picking, Cancel takes its place.
        .navigationBarBackButtonHidden(isSelecting)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                BottomActionBar { removeButton }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationDestination(item: $openQattah) { qattah in
            QattahDetailView(qattahId: qattah.id, title: qattah.title)
        }
        .sheet(item: $showPeopleOf) { QattahPeopleSheet(qattah: $0) }
        .alert(removeTitle,
               isPresented: Binding(get: { !toRemove.isEmpty }, set: { if !$0 { toRemove = [] } })) {
            Button("Remove", role: .destructive) {
                let items = toRemove
                Task { await remove(items) }
            }
            Button("Cancel", role: .cancel) { toRemove = [] }
        } message: {
            Text(toRemove.count == 1
                 ? "It goes from your list only. Everyone else still sees it, and the payments stay in your history."
                 : "They go from your list only. Everyone else still sees them, and the payments stay in your history.")
        }
        .trackScreen("Completed Qattahs")
        // The tab stops listening while this page covers it.
        .task { await viewModel.start() }
        // The last one was removed: nothing left to show here.
        .onChange(of: rows.isEmpty) { _, isEmpty in
            if isEmpty && openQattah == nil { dismiss() }
        }
    }

    private func card(_ row: QattahRow) -> some View {
        // (Plain gestures, like the Lammah tab: a NavigationLink took the drag.)
        SwipeButtonsRow(id: row.id, actions: isSelecting ? [] : [
            SwipeButton(.remove, spoken: "Remove \(row.qattah.title)") { toRemove = [row.qattah] },
        ], openId: $openRow, hasMenu: false) {
            QattahCard(row: row, selection: isSelecting ? selectedIds.contains(row.id) : nil) {
                if isSelecting { tap(row) } else { showPeopleOf = row.qattah }
            }
            .onTapGesture { tap(row) }
            .onLongPressGesture(minimumDuration: 0.4) { startSelecting(row) }
            .accessibilityAddTraits(.isButton)
            .accessibilityActions {
                if !isSelecting { Button("Select") { startSelecting(row) } }
            }
        }
    }

    // MARK: - Removing

    private var removeTitle: String {
        toRemove.count == 1 ? "Remove \(toRemove[0].title)?" : "Remove \(toRemove.count) Qattahs?"
    }

    /// Plain teal text in the bar.
    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.qattah)
                .fixedSize()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var removeButton: some View {
        let count = picked.count
        return Button { toRemove = picked } label: {
            HStack(spacing: Space.s8) {
                BenahIconView(.trash, size: 18)
                Text(count == 0 ? "Remove" : "Remove (\(count))")
                    .benahFont(.bodyMStrong)
                    .contentTransition(.numericText())
            }
            .foregroundStyle(Color.benah.danger)
            .padding(.horizontal, Space.s24)
            .frame(minHeight: 48)
            .background(Color.benah.dangerTint, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(count == 0)
        .opacity(count == 0 ? 0.5 : 1)
        .accessibilityLabel(count == 0 ? "Remove" : "Remove \(count) selected")
    }

    // MARK: - Selecting

    private func animated(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .snappy, change)
    }

    private func tap(_ row: QattahRow) {
        if isSelecting {
            animated {
                if selectedIds.contains(row.id) { selectedIds.remove(row.id) } else { selectedIds.insert(row.id) }
            }
        } else {
            openQattah = row.qattah
        }
    }

    /// Nothing ticked yet, or the card that was held.
    private func startSelecting(_ row: QattahRow? = nil) {
        guard !isSelecting else { return }
        animated {
            isSelecting = true
            selectedIds = row.map { [$0.id] } ?? []
        }
    }

    private func stopSelecting() {
        animated {
            isSelecting = false
            selectedIds = []
        }
    }

    private func remove(_ items: [Qattah]) async {
        toRemove = []
        stopSelecting()
        var removed: [Qattah] = []
        do {
            for qattah in items {
                try await viewModel.hide(qattah)
                removed.append(qattah)
            }
        } catch {
            toasts.show(error.qattahText, tone: .danger, reduceMotion: reduceMotion)
        }
        guard !removed.isEmpty else { return }
        let done = removed
        // The page may be gone by then (nothing left on it): these stay for the undo.
        let list = viewModel, center = toasts
        let text = done.count == 1 ? "\(done[0].title) removed" : "\(done.count) Qattahs removed"
        toasts.show(done.count == items.count ? text : "\(text), the rest couldn't be", reduceMotion: reduceMotion) {
            do {
                for qattah in done { try await list.hide(qattah, false) }
                center.show(done.count == 1 ? "\(done[0].title) is back" : "\(done.count) Qattahs are back", tone: .info)
            } catch {
                center.show("Couldn't undo it. Try again later.", tone: .danger)
            }
        }
    }
}
