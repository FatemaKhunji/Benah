// JamiyaTermsView.swift
// The terms sheet shown before creating or joining a Jam'iya:
// 4 key points with icons, the full terms folded underneath, and "Agree and …" at the bottom.
// Draft text, reviewed by the team (see the "Jam'iya: ila Bank analysis" doc).

import SwiftUI

enum JamiyaTerms {
    enum Purpose { case create, join }

    static func keyPoints(for purpose: Purpose) -> [(icon: BenahIcon, text: String)] {
        switch purpose {
        case .create:
            [(.users, "You manage it and invite only people you trust."),
             (.calendar, "Everyone pays on time every month until the last payout."),
             (.bank, "Benah isn't a bank and doesn't guarantee payments."),
             (.lock, "Once it starts, it runs until everyone is paid.")]
        case .join:
            [(.calendar, "You'll pay on time every month until the last payout."),
             (.users, "Another member may not pay; you accept that risk."),
             (.bank, "Benah isn't a bank and doesn't guarantee payments."),
             (.lock, "You can leave before it starts, not after.")]
        }
    }

    static let sections: [(title: String, text: String)] = [
        ("What Benah does", "Benah helps a group organise a Jam'iya: who pays, how much, when, and who receives each month. Benah is not a bank and is not part of the agreement between members."),
        ("Payments", "In this version payments are simulated: no real money moves through the app. Members settle money between themselves."),
        ("Ending a Jam'iya", "The host can delete it before it starts. Once started, it runs until every member has received their payout."),
        ("The host", "The host sets the name, the monthly amount, the number of members (one turn each, one month per turn) and the start date, and can change them until the Jam'iya starts."),
        ("Members", "Each member chooses one free turn and may swap turns with another member if both agree. A member can leave before the start; after the start they stay until the last payout."),
        ("Paying on time", "Contributions are due each month on the payment day. Benah reminds members the day before and tells the group if a payment is missed."),
        ("Your details", "The other members see your name and your turn. If you invite someone, you confirm they're happy for their details to be shared."),
        ("Using Benah fairly", "No fake accounts, no business use, no harassment. Benah can restrict an account that breaks these rules."),
        ("Changes", "We may update these terms; we'll show the new version in the app."),
        ("Questions or problems", "Use \"Report a problem\" in any Jam'iya."),
    ]
}

/// Bottom sheet: key points → folded full terms → "Agree and create / join".
struct JamiyaTermsSheet: View {
    let purpose: JamiyaTerms.Purpose
    let onAgree: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    @State private var openSection: Int?

    private var visibleSections: [(offset: Int, element: (title: String, text: String))] {
        Array(JamiyaTerms.sections.enumerated()).prefix(showAll ? JamiyaTerms.sections.count : 3).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text(purpose == .create ? "Before you create it" : "Before you join")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s8)

                VStack(alignment: .leading, spacing: Space.s12) {
                    ForEach(Array(JamiyaTerms.keyPoints(for: purpose).enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .top, spacing: Space.s12) {
                            BenahIconView(point.icon, size: 18)
                                .foregroundStyle(Color.benah.jamiya)
                                .frame(width: 34, height: 34)
                                .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(point.text)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textPrimary)
                                .padding(.top, 6)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("Full terms")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .padding(.bottom, Space.s4)
                    ForEach(visibleSections, id: \.offset) { index, section in
                        sectionRow(index: index, title: section.title, text: section.text)
                    }
                    if !showAll {
                        Button("Show all \(JamiyaTerms.sections.count) sections") {
                            withAnimation(.snappy) { showAll = true }
                        }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .padding(.top, Space.s12)
                    }
                }
                .padding(.top, Space.s8)
                .overlay(alignment: .top) { Divider() }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button(purpose == .create ? "Agree and create" : "Agree and join") {
                    dismiss()
                    onAgree()
                }
                .buttonStyle(.benah(.primary))
                Button("Cancel") { dismiss() }
                    .buttonStyle(.benah(.tertiary))
            }
        }
        .benahScreenBackground()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func sectionRow(index: Int, title: String, text: String) -> some View {
        let isOpen = openSection == index
        return VStack(alignment: .leading, spacing: Space.s8) {
            Button {
                withAnimation(.snappy) { openSection = isOpen ? nil : index }
            } label: {
                HStack {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    BenahIconView(.chevron, size: 13)
                        .foregroundStyle(Color.benah.textTertiary)
                        .rotationEffect(.degrees(isOpen ? -90 : 90))
                }
                .padding(.vertical, Space.s12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                Text(text)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .padding(.bottom, Space.s12)
            }
            Divider()
        }
    }
}
