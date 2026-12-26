// QattahReviewSheet.swift
// The last look before the payment requests go out: the total and what each person pays.

import SwiftUI

struct QattahReviewSheet: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onSend: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var shares: [String: Money] {
        switch viewModel.savedKind {
        case .equal: viewModel.equalShares
        case .custom: viewModel.customShares
        default: [:]
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(viewModel.title) {
                    LabeledContent("Total", value: (viewModel.byItems ? viewModel.receiptTotal : viewModel.amount ?? .zero).formatted())
                    if viewModel.byItems {
                        LabeledContent("Items", value: "\(viewModel.items.count)")
                    }
                }
                Section {
                    ForEach(viewModel.participantIds, id: \.self) { id in
                        LabeledContent(viewModel.name(for: id), value: shares[id]?.formatted() ?? "")
                    }
                } header: {
                    Text(viewModel.byItems ? "Sent to" : "Each person pays")
                } footer: {
                    Text(viewModel.byItems
                         ? "Each person chooses what they had and pays straight away. You confirm yours in the Qattah."
                         : "Your part counts as paid, because you paid the bill.")
                }
            }
            .scrollContentBackground(.hidden)
            .benahScreenBackground()
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(viewModel.isSaving ? "Sending…" : "Send payment requests", action: onSend)
                    .buttonStyle(.benah(.primary))
                    .disabled(!viewModel.canCreate)
                    .padding(.horizontal, Space.s20)
                    .padding(.vertical, Space.s12)
                    .background(Color.benah.bgCanvas)
            }
            .alert("Couldn't save", isPresented: Binding(get: { viewModel.errorMessage != nil },
                                                         set: { if !$0 { viewModel.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }
}
