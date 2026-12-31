// QattahMyPaymentSheet.swift
// What a member sees about the payment they recorded: who they owe, how much, and that the
// host has not confirmed it yet (or that the host says it did not arrive).
// The same small sheet as a Jam'iya debt.
//
// 📘 Learning note: presentationDetents
// A sheet can be as tall as its content. `.presentationDetents([.height(…)])` sets that
// height, so a short message does not open a full-screen sheet.

import SwiftUI

struct QattahMyPaymentSheet: View {
    let payment: QattahPayment
    let hostName: String
    let qattahTitle: String
    /// The host said it did not arrive.
    let refused: Bool
    /// A receipt: what they chose, so they can see what the host is checking.
    var items: [QattahPickedLine] = []
    /// After more than one payment the list is everything chosen so far.
    var itemsTitle = "What you had"
    /// "Record it again" (only when refused).
    let recordAgain: () -> Void
    /// Report a problem about this payment (30 Dec, Sarah): the admin who takes it can see it.
    var onReport: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private var first: String { hostName.split(separator: " ").first.map(String.init) ?? hostName }

    var body: some View {
        ScrollView {
        VStack(spacing: Space.s20) {
            VStack(spacing: Space.s4) {
                AvatarView(initials: hostName.initials, size: .large)
                    .padding(.bottom, Space.s4)
                Text(refused ? "\(first) didn't receive it" : "Waiting for \(first)")
                    .benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                Text(payment.amount.formatted())
                    .benahFont(.amountXL).foregroundStyle(Color.benah.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(qattahTitle)
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)

            Text(refused
                 ? "Check it with \(first), then record it again."
                 : "\(first) needs to confirm they received your payment. It counts once they do.")
                .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)

            QattahPickedItemsCard(title: itemsTitle, lines: items)

            if refused {
                Button("Record it again") { recordAgain() }
                    .buttonStyle(.benah(.primary))
            }
            if let onReport {
                Button("Report a problem") { onReport() }
                    .buttonStyle(.benah(.tertiary))
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .benahScreenBackground()
        .presentationDetents(items.isEmpty ? [.height((refused ? 380 : 340) + (onReport == nil ? 0 : 56))] : [.medium, .large])
        .presentationBackground(Color.benah.bgCanvas)
        .presentationDragIndicator(.visible)
    }
}
