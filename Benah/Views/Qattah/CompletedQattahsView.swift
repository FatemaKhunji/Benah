// CompletedQattahsView.swift
// The finished Qattahs, on their own page. Opened from the Completed row on the Qattah tab,
// like CompletedJamiyasView.
// Tap a card to open it; swipe left to remove it; press and hold to pick several.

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
    /// Press and hold a card: pick several to remove at once.
    @State private var isSelecting = false
    @State private var selectedIds: Set<String> = []

    private var rows: [QattahRow] {
        guard case .loaded(let sections) = viewModel.state else { return [] }
        return sections.only(filter).completed
    }

    var body: some View {
        let rows = rows
        ScrollView {
            VStack(spacing: Space.s12) {
                ForEach(rows) { card($0) }
            }
            .padding(Space.s20)
            .frame(maxWidth: 700) // stays readable on iPad
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Completed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Group {
                    if isSelecting {
                        Text("\(selectedIds.count) selected").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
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
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { toRemove = rows.map(\.qattah).filter { selectedIds.contains($0.id) } } label: {
                        BenahIconView(.trash, size: 18)
                            .foregroundStyle(selectedIds.isEmpty ? Color.benah.textTertiary : Color.benah.danger)
                    }
                    .disabled(selectedIds.isEmpty)
                    .accessibilityLabel("Delete selected")
                    Button { stopSelecting() } label: {
                        BenahIconView(.close, size: 16)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .accessibilityLabel("Stop selecting")
                }
            }
        }
        .navigationDestination(item: $openQattah) { qattah in
            QattahDetailView(qattahId: qattah.id, title: qattah.title)
        }
        .sheet(item: $showPeopleOf) { QattahPeopleSheet(qattah: $0) }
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
        SwipeActionsRow(actions: isSelecting ? [] : [
            SwipeAction(title: "Delete", icon: .trash, tint: Color.benah.danger) { toRemove = [row.qattah] },
        ], style: .square) {
            QattahCard(row: row, selection: isSelecting ? selectedIds.contains(row.id) : nil) {
                if isSelecting { tap(row) } else { showPeopleOf = row.qattah }
            }
            .onTapGesture { tap(row) }
            .onLongPressGesture(minimumDuration: 0.4) { longPress(row) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Select to remove") { longPress(row) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    // MARK: - Removing

    private var removeTitle: String {
        toRemove.count == 1 ? "Delete \(toRemove[0].title)?" : "Delete \(toRemove.count) Qattahs?"
    }

    private func tap(_ row: QattahRow) {
        if isSelecting {
            if selectedIds.contains(row.id) { selectedIds.remove(row.id) } else { selectedIds.insert(row.id) }
        } else {
            openQattah = row.qattah
        }
    }

    /// Start picking, with this one already ticked.
    private func longPress(_ row: QattahRow) {
        guard !isSelecting else { return }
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
            for qattah in items { try await viewModel.hide(qattah) }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
