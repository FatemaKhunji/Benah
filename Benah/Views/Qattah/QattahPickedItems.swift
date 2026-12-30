// QattahPickedItems.swift
// What someone chose on a receipt, as a small list: "A + Type-C Output Car × 1". It is shown
// where the choice is confirmed: in the pay sheet, in the member's "Waiting for ..." sheet
// and on the host's check screen, so both sides see the same items.
//
// 📘 Learning note: one list, three screens
// `pickedLines` turns the saved choice (item id → parts) into plain lines once, and the
// card only draws them, so the member and the host can't see different things.

import SwiftUI

/// One line of a choice: the item and how much of it.
struct QattahPickedLine: Identifiable, Hashable {
    let id: String
    let name: String
    /// "1", "2", "½" ...
    let quantity: String
}

extension Qattah {
    /// The lines of a choice (item id → parts), in the order of the receipt.
    func pickedLines(from choice: [String: Int]) -> [QattahPickedLine] {
        items.compactMap { item in
            let parts = choice[item.id] ?? 0
            guard parts > 0 else { return nil }
            return QattahPickedLine(id: item.id, name: item.name, quantity: ReceiptItem.text(parts: parts))
        }
    }

    /// Only what is new in `choice`: the pieces beyond what this person already saved (and
    /// so already paid for or sent). When nothing is new (a payment recorded again after
    /// "not received"), it is the whole choice.
    func pickedLines(adding choice: [String: Int], for userId: String) -> [QattahPickedLine] {
        let saved = picks[userId] ?? [:]
        var extra: [String: Int] = [:]
        for (id, parts) in choice where parts > (saved[id] ?? 0) { extra[id] = parts - (saved[id] ?? 0) }
        return pickedLines(from: extra.isEmpty ? choice : extra)
    }

    /// True when this person sent more than one payment (so their saved choice is the sum).
    func hasSeveralPayments(of userId: String) -> Bool {
        (payments ?? [:]).values.filter { $0.payerId == userId }.count > 1
    }

    /// What this person chose on the receipt (empty when this isn't a receipt).
    func pickedLines(of userId: String) -> [QattahPickedLine] {
        kind == .itemised ? pickedLines(from: picks[userId] ?? [:]) : []
    }
}

/// A step of its own before paying (or before the host confirms theirs): the items, what they
/// cost, and "Confirm". Paying opens after it, so the pay sheet stays only about paying.
struct QattahConfirmItemsSheet: View {
    let lines: [QattahPickedLine]
    let totalLabel: String
    let total: Money
    let buttonTitle: String
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    QattahPickedItemsCard(title: "Your items", lines: lines)
                    HStack {
                        Text(totalLabel)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Spacer()
                        Text(total.formatted())
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .benahCard()
                }
                .padding(Space.s20)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button(buttonTitle) { onConfirm() }
                        .buttonStyle(.benah(.primary))
                    Button("Back") { dismiss() }
                        .buttonStyle(.benah(.tertiary))
                }
            }
            .benahScreenBackground()
            .navigationTitle("Confirm your items")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// The card: a title and the lines. Draws nothing when there are none.
struct QattahPickedItemsCard: View {
    let title: String
    let lines: [QattahPickedLine]

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text(title)
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(lines) { line in
                    HStack(alignment: .firstTextBaseline) {
                        Text(line.name)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textPrimary)
                        Spacer(minLength: Space.s8)
                        Text("× \(line.quantity)")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .benahCard()
        }
    }
}
