// UnclaimedItemsSheet.swift
// Task R4: before finalising a receipt, the host decides about each item nobody ticked:
// share it between everyone, give it to the person who had it, or leave it out.
// Nothing is chosen in advance, so nobody is charged for something by accident.

import SwiftUI

struct UnclaimedItemsSheet: View {
    let viewModel: QattahDetailViewModel
    var onFinalise: ([String: Qattah.UnclaimedChoice]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var choices: [String: Qattah.UnclaimedChoice] = [:]

    /// Live: if someone ticks an item meanwhile, it leaves the list.
    private var items: [ReceiptItem] { viewModel.qattah?.unpickedItems ?? [] }
    private var people: [String] { viewModel.qattah?.participantIds ?? [] }
    private var allChosen: Bool { items.allSatisfy { choices[$0.id] != nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(items) { item in
                        Picker(selection: choice(for: item.id)) {
                            Text("Choose").tag(Qattah.UnclaimedChoice?.none)
                            Text("Share between everyone").tag(Qattah.UnclaimedChoice?.some(.everyone))
                            ForEach(people, id: \.self) { id in
                                Text(viewModel.name(for: id)).tag(Qattah.UnclaimedChoice?.some(.person(id)))
                            }
                            Text("Leave out").tag(Qattah.UnclaimedChoice?.some(.leaveOut))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .benahFont(.bodyM)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Text(item.lineTotal.formatted())
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                } header: {
                    HStack {
                        Text("Nobody ticked these")
                        Spacer()
                        Button("Share all") {
                            for item in items { choices[item.id] = .everyone }
                        }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .textCase(nil)
                    }
                } footer: {
                    Text("Leave out: nobody is asked to pay for it, so you cover it.")
                }
            }
            .scrollContentBackground(.hidden)
            .benahScreenBackground()
            .navigationTitle("Unclaimed items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not yet") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Finalise and ask for payment") {
                    onFinalise(choices)
                    dismiss()
                }
                .buttonStyle(.benah(.primary))
                .disabled(!allChosen)
                .padding(.horizontal, Space.s20)
                .padding(.vertical, Space.s12)
                .background(Color.benah.bgCanvas)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choice(for itemId: String) -> Binding<Qattah.UnclaimedChoice?> {
        Binding(get: { choices[itemId] }, set: { choices[itemId] = $0 })
    }
}
