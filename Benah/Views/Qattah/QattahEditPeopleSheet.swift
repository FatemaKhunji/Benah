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

    init(detail: QattahDetailViewModel, qattah: Qattah) {
        self.detail = detail
        self.qattah = qattah
        _viewModel = State(initialValue: QattahSetupViewModel(editing: qattah, session: detail.session))
    }

    private var hasChanges: Bool {
        viewModel.selectedIds != Set(qattah.participantIds.filter { $0 != qattah.hostId })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    QattahAddPeople(viewModel: viewModel)
                    if qattah.kind == .custom, !viewModel.selectedIds.isEmpty {
                        QattahCustomAmounts(viewModel: viewModel)
                    }
                    Text(note)
                        .benahFont(.caption)
                        .foregroundStyle(hasChanges && viewModel.peopleProblem != nil ? Color.benah.danger
                                                                                      : Color.benah.textSecondary)
                }
                .padding(Space.s20)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle("Edit people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(detail.isWorking ? "Saving…" : "Save") { save() }
                        .disabled(!hasChanges || viewModel.peopleProblem != nil || detail.isWorking)
                }
            }
            .task(id: viewModel.selectedIds) { await viewModel.loadNames() }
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

    /// What's wrong, or what saving does.
    private var note: String {
        if hasChanges, let problem = viewModel.peopleProblem { return problem }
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
            if await detail.setPeople(others, shares: qattah.kind == .custom ? viewModel.customShares : nil) {
                dismiss()
                toasts.show("People updated")
            }
        }
    }
}
