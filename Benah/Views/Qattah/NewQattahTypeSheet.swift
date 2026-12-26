// NewQattahTypeSheet.swift
// Task Q1 (Ghufran Shehab). Figma: "NewQattah-ChooseType".
// Slides up from "New Qattah" on the Qattah home screen. Tapping a type closes the sheet
// and the Qattah home opens that type's setup as a normal full page (QattahSetupView:
// Q2 equal, Q3 custom, Q4 target, Q5 flexible). Scanning a receipt is inside the two splits.

import SwiftUI

struct NewQattahTypeSheet: View {
    /// The type tapped. The sheet closes itself; the caller opens the setup page.
    var onChoose: (Qattah.Kind) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s20) {
                    Text("What do you need?")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)

                    group("Split a cost", kinds: [.equal, .custom])
                    group("Collect voluntary contributions", kinds: [.target, .flexible])
                }
                .padding(.horizontal, Space.s20)
                .padding(.bottom, Space.s32)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .benahScreenBackground()
            .navigationTitle("New Qattah")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func group(_ title: LocalizedStringKey, kinds: [Qattah.Kind]) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(title)
                .benahFont(.overline)
                .foregroundStyle(Color.benah.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                    if index > 0 {
                        Divider().padding(.leading, 56)
                    }
                    Button {
                        onChoose(kind)
                        dismiss()
                    } label: {
                        kindRow(kind)
                    }
                    .buttonStyle(.plain)
                }
            }
            .benahCard(padding: Space.s16)
        }
    }

    private func kindRow(_ kind: Qattah.Kind) -> some View {
        HStack(spacing: Space.s12) {
            BenahIconView(kind.icon, size: 20)
                .foregroundStyle(Color.benah.qattah)
                .frame(width: 44, height: 44)
                .background(Color.benah.qattahTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(kind.summary)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            BenahIconView(.chevron, size: 14)
                .foregroundStyle(Color.benah.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.s8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Text and icons for each kind of Qattah

extension Qattah.Kind {
    var title: String {
        switch self {
        case .equal: "Equal split"
        case .custom: "Custom split"
        case .itemised: "Receipt split"
        case .target: "Target collection"
        case .flexible: "Flexible collection"
        }
    }

    var summary: String {
        switch self {
        case .equal: "Same share for everyone. Type the bill or scan it"
        case .custom: "Different amounts, or scan and pick your items"
        case .itemised: "Everyone picks the items they had"
        case .target: "Collect towards a goal, e.g. a gift"
        case .flexible: "No target: each person chooses what to give"
        }
    }

    var icon: BenahIcon {
        switch self {
        case .equal: .qattah
        case .custom: .sliders
        case .itemised: .scan
        case .target: .target
        case .flexible: .gift
        }
    }

    /// The big title on the setup page.
    var headline: String {
        switch self {
        case .equal: "Split equally"
        case .custom: "Split by amount"
        case .itemised: "Split a receipt"
        case .target: "Collect for a goal"
        case .flexible: "Collect any amount"
        }
    }

    /// The line under it.
    var explanation: String {
        switch self {
        case .equal: "Everyone pays the same share."
        case .custom: "Each person pays their own amount."
        case .itemised: "Everyone pays for what they had."
        case .target: "Everyone gives what they want until you reach it."
        case .flexible: "No target. Each person chooses what to give."
        }
    }
}
