// QattahReviewSheet.swift
// The last look before the payment requests go out: the total and what each person pays.

import SwiftUI

struct QattahReviewSheet: View {
    @Bindable var viewModel: QattahSetupViewModel
    var onSend: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var showAgreement = false

    private var shares: [String: Money] {
        switch viewModel.savedKind {
        case .equal: viewModel.equalShares
        case .custom: viewModel.customShares
        default: [:]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s20) {
                    QattahHero(icon: viewModel.savedKind.icon, title: viewModel.title,
                               subtitle: viewModel.savedKind.explanation)
                    VStack(spacing: Space.s12) {
                        QattahValueRow(label: "Total", value: (viewModel.byItems ? viewModel.receiptTotal
                                                                                 : viewModel.amount ?? .zero).formatted(),
                                       isMain: true)
                        if viewModel.byItems {
                            QattahValueRow(label: "Items", value: "\(viewModel.items.count)")
                        }
                    }
                    .benahCard()
                    VStack(alignment: .leading, spacing: Space.s12) {
                        QattahCardTitle(title: viewModel.byItems ? "Sent to" : "Each person pays",
                                        count: viewModel.participantIds.count)
                        ForEach(viewModel.participantIds, id: \.self) { id in
                            HStack(spacing: Space.s12) {
                                AvatarView(initials: viewModel.name(for: id).initials)
                                QattahValueRow(label: viewModel.name(for: id), value: shares[id]?.formatted() ?? "")
                            }
                            Divider()
                        }
                        Text(viewModel.byItems
                             ? "Each person chooses what they had and pays straight away. You confirm yours in the Qattah."
                             : "Your part counts as paid, because you paid the bill.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .benahCard()
                }
                .padding(Space.s20)
            }
            .setsSheetHeight()
            .benahScreenBackground()
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(viewModel.isSaving ? "Sending…" : "Send payment requests") {
                    // The rules are accepted once per account.
                    if session.hasAcceptedTerms(for: .qattah) { onSend() } else { showAgreement = true }
                }
                    .buttonStyle(.benah(.primary))
                    .disabled(!viewModel.canCreate)
                    .padding(.horizontal, Space.s20)
                    .padding(.vertical, Space.s12)
                    .background(Color.benah.bgCanvas)
            }
            .sheet(isPresented: $showAgreement) {
                GroupTermsSheet(module: .qattah, purpose: .create, onAgree: onSend)
            }
            .alert("Couldn't save", isPresented: Binding(get: { viewModel.errorMessage != nil },
                                                         set: { if !$0 { viewModel.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .fittedSheet()
    }
}
