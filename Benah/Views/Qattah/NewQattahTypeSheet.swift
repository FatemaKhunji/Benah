// NewQattahTypeSheet.swift
// Task Q1 (Ghufran Shehab). Figma: "NewQattah-ChooseType".
// Slides up from "New Qattah" on the Qattah home screen. Tapping a type opens its
// setup as a normal page inside the sheet (back arrow returns here). Each option opens QattahSetupView
// (Q2 equal, Q3 custom, Q4 target, Q5 flexible); the receipt option is R1.

import SwiftUI

struct NewQattahTypeSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The pages opened inside the sheet (one at most: the chosen type's setup).
    @State private var path: [Qattah.Kind] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s20) {
                    Text("What do you need?")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)

                    group("Split a cost", kinds: [.equal, .custom, .itemised])
                    group("Collect voluntary contributions", kinds: [.target, .flexible])

                    HStack(alignment: .top, spacing: Space.s12) {
                        BenahIconView(.info, size: 18)
                            .foregroundStyle(Color.benah.info)
                            .accessibilityHidden(true)
                        Text("Contributions are voluntary: people choose their own amount.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .padding(Space.s16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.infoTint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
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
            .navigationDestination(for: Qattah.Kind.self) { kind in
                if kind == .itemised {
                    // Receipt scanning is tasks Q5–Q8.
                    ComingSoonView(title: kind.title, module: .qattah, note: kind.taskNote)
                } else {
                    // Created: close the whole sheet, back to the Qattah home.
                    QattahSetupView(kind: kind) { dismiss() }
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
                    Button { path.append(kind) } label: {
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
        case .itemised: "Scan a receipt"
        case .target: "Target collection"
        case .flexible: "Flexible collection"
        }
    }

    var summary: String {
        switch self {
        case .equal: "Same share for everyone included"
        case .custom: "Set different amounts or include only some people"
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

    /// Which task builds this kind's screens (shown on the placeholder).
    var taskNote: String {
        switch self {
        case .equal: "Task Q2"
        case .custom: "Task Q3"
        case .target: "Task Q4"
        case .flexible: "Task Q5"
        case .itemised: "Tasks R1–R4"
        }
    }
}
