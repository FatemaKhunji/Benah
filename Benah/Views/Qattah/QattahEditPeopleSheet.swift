// QattahEditPeopleSheet.swift
// ⋯ → "Edit people": the host adds or removes people, until someone else has paid.
// It uses the same pieces as New Qattah, filled with what was sent.

import SwiftUI

struct QattahEditPeopleSheet: View {
    let detail: QattahDetailViewModel
    let qattah: Qattah

    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: QattahSetupViewModel
    @State private var search = ContactSearch()
    @State private var confirmRemoving = false
    /// Who was in it when this opened. Someone who joins with the code meanwhile isn't
    /// on this list, so they must not count as removed.
    @State private var known: [String]

    init(detail: QattahDetailViewModel, qattah: Qattah) {
        self.detail = detail
        self.qattah = qattah
        _viewModel = State(initialValue: QattahSetupViewModel(editing: qattah, session: detail.session))
        _known = State(initialValue: qattah.currentIds)
    }

    private var hasChanges: Bool {
        viewModel.selectedIds != Set(known.filter { $0 != qattah.hostId })
    }

    /// In it now, and taken out here.
    private var removedIds: [String] {
        known.filter { $0 != qattah.hostId && !viewModel.selectedIds.contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    QattahAddPeople(viewModel: viewModel, search: search)
                    if qattah.kind == .custom, !viewModel.selectedIds.isEmpty {
                        QattahCustomAmounts(viewModel: viewModel)
                    }
                    if hasChanges, let problem = viewModel.peopleError {
                        QattahFieldError(text: problem)
                    } else {
                        Text(note)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .padding(Space.s20)
            }
            .scrollDismissesKeyboard(.interactively)
            .contactSuggestions(search)
            .benahScreenBackground()
            .navigationTitle("Edit people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(detail.isWorking ? "Saving…" : "Save") {
                        if removedIds.isEmpty { save() } else { confirmRemoving = true }
                    }
                        .disabled(!hasChanges || viewModel.peopleProblem != nil || detail.isWorking)
                }
            }
            .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
            .alert("Remove \(removedIds.count == 1 ? detail.name(for: removedIds[0]) : "\(removedIds.count) people")?",
                   isPresented: $confirmRemoving) {
                Button("Remove", role: .destructive) { save() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(detail.removingNote(removedIds))
            }
            .alert("Couldn't save", isPresented: Binding(get: { detail.peopleError != nil },
                                                         set: { if !$0 { detail.peopleError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(detail.peopleError ?? "")
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(detail.isWorking)
    }

    /// What saving does.
    private var note: String {
        switch qattah.kind {
        case .equal:
            guard let share = viewModel.equalShares.values.max() else { return "" }
            return "\(qattah.total.formatted()) between \(viewModel.participantIds.count) people: up to \(share.formatted()) each."
        case .custom: return "The amounts must still add up to \(qattah.total.formatted())."
        case .itemised: return "Everyone chooses what they had."
        case .target, .flexible: return "New people get an invitation to accept or decline."
        }
    }

    private func save() {
        Task {
            // The order on screen (A–Z), without the host.
            let others = viewModel.participantIds.filter { $0 != qattah.hostId }
            if await detail.setPeople(others, shares: qattah.kind == .custom ? viewModel.customShares : nil, known: known) {
                dismiss()
                toasts.showPeopleChange(detail, "People updated")
            }
        }
    }
}

extension ToastCenter {
    /// After people changed: with Undo when it can put everything back as it was.
    func showPeopleChange(_ detail: QattahDetailViewModel, _ text: String) {
        guard let change = detail.lastPeopleChange else { return show(text) }
        show(text) {
            do {
                try await detail.undo(change)
                self.show("Undone", tone: .info)
            } catch {
                self.show(error.qattahText, tone: .danger)
            }
        }
    }
}
