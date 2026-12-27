// JamiyaTermsView.swift
// The terms sheet shown before creating or joining a Jam'iya:
// 4 key points with icons, then the rules that matter most with "Agree and …" and "Decline".
// JamiyaRulesView has all the rules (also in the ⋯ menu of a running Jam'iya).
// Draft text, reviewed by the team (see the "Jam'iya: ila Bank analysis" doc).

import SwiftUI

enum JamiyaTerms {
    enum Purpose { case create, join }

    static func keyPoints(for purpose: Purpose) -> [(icon: BenahIcon, title: String, text: String)] {
        switch purpose {
        case .create:
            [(.users, "You're the host", "You manage it and invite only people you trust."),
             (.calendar, "Everyone pays monthly", "Everyone pays on time every month until the last payout."),
             (.bank, "Benah isn't a bank", "Benah helps you organise the Jam'iya, but it doesn't hold money or guarantee that members pay."),
             (.lock, "It runs to the end", "Once it starts, it runs until everyone is paid.")]
        case .join:
            [(.calendar, "You pay every month", "You'll pay on time every month until the last payout."),
             (.users, "Members can miss payments", "Another member may not pay; you accept that risk."),
             (.bank, "Benah isn't a bank", "Benah helps you organise the Jam'iya, but it doesn't hold money or guarantee that members pay."),
             (.lock, "Leaving", "You can leave before it starts, not after.")]
        }
    }

    /// The last card, just before agreeing.
    static let mustKnow = [
        "Benah doesn't move any money. You pay outside the app and only record it here.",
        "If you're more than 3 days late, the payment becomes a debt.",
        "You can't leave or be replaced after it starts.",
        "Benah can remind people, but can't make them pay.",
    ]

    static let rules: [(icon: BenahIcon, title: String, rules: [String])] = [
        (.card, "Paying", [
            "Benah doesn't move any money. You pay outside the app, then record it here.",
            "Each round, everyone else pays the receiver one full payment.",
            "Record it with a reference and screenshot. For cash, both are optional.",
            "Receivers: check your bank or BenefitPay before you confirm. If you don't answer in 3 days, the host decides.",
        ]),
        (.clock, "Missing a payment", [
            "You have 3 days after the due date, with reminders.",
            "After that, you owe the receiver. The next round still starts on its date.",
            "Anyone can choose to cover you. Then you owe them instead.",
        ]),
        (.receipt, "Money owed", [
            "Debts between the same two people cancel out.",
            "Repay with the same proof. The person owed confirms it, or can forgive the debt.",
            "It stays owed after the last round.",
        ]),
        (.swap, "Turns and leaving", [
            "With a debt, you can't move to an earlier turn.",
            "After the start, nobody can leave, be removed or be replaced.",
        ]),
    ]

    static let sections: [(title: String, text: String)] = [
        ("What Benah does", "Benah helps a group organise a Jam'iya: who pays, how much, when, and who receives each month. Benah is not a bank and is not part of the agreement between members."),
        ("Ending a Jam'iya", "The host can delete it before it starts. Once started, it runs until every member has received their payout."),
        ("The host", "The host sets the name, the monthly amount, the number of members (one turn each, one month per turn) and the start date, and can change them until the Jam'iya starts."),
        ("Members", "Each member chooses one free turn and may swap turns with another member if both agree. A member can leave before the start; after the start they stay until the last payout."),
        ("Your details", "The other members see your name and your turn. If you invite someone, you confirm they're happy for their details to be shared."),
        ("Using Benah fairly", "No fake accounts, no business use, no harassment. Benah can restrict an account that breaks these rules."),
        ("Changes", "We may update these terms; we'll show the new version in the app."),
        ("Questions or problems", "Use \"Report a problem\" in any Jam'iya."),
    ]
}

/// Option C3: one key point per card, swiped or stepped through with "Next";
/// the last card lists the main rules, with "Agree and create / join" and "Decline".
/// All the rules open on their own sheet. Shown for every Jam'iya.
struct JamiyaTermsSheet: View {
    let purpose: JamiyaTerms.Purpose
    let onAgree: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var showFullTerms = false

    private var points: [(icon: BenahIcon, title: String, text: String)] { JamiyaTerms.keyPoints(for: purpose) }
    /// The rules card comes after the key points.
    private var pageCount: Int { points.count + 1 }
    private var isLast: Bool { page == pageCount - 1 }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text(purpose == .create ? "Before you create it" : "Before you join")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s16)

                TabView(selection: $page) {
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        card(point, index: index)
                            .padding(.horizontal, Space.s20)
                            .tag(index)
                    }
                    rulesCard
                        .padding(.horizontal, Space.s20)
                        .tag(points.count)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 6) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? Color.benah.jamiya : Color.benah.borderStrong)
                            .frame(width: index == page ? 20 : 8, height: 8)
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: page)
                .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button(isLast ? (purpose == .create ? "Agree and create" : "Agree and join") : "Got it, next") {
                        if isLast {
                            dismiss()
                            Task { await session.recordTermsAccepted() }
                            onAgree()
                        } else if reduceMotion {
                            page += 1
                        } else {
                            withAnimation(.snappy) { page += 1 }
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    if isLast {
                        Button("Decline") { dismiss() }.buttonStyle(.benah(.secondary))
                    }
                    Button("Read all the rules") { showFullTerms = true }
                        .buttonStyle(.benah(.tertiary))
                }
            }
            .benahScreenBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Cancel")
                }
            }
            // Its own sheet, as in the ⋯ menu: not pushed inside this one.
            .sheet(isPresented: $showFullTerms) { JamiyaRulesSheet() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("\(pageCount) of \(pageCount)")
                .benahFont(.captionStrong)
                .foregroundStyle(Color.benah.jamiya)
            Text("Do you accept the rules?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            RuleList(rules: JamiyaTerms.mustKnow)
        }
        .padding(Space.s24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func card(_ point: (icon: BenahIcon, title: String, text: String), index: Int) -> some View {
        VStack(spacing: Space.s16) {
            BenahIconView(point.icon, size: 34)
                .foregroundStyle(Color.benah.jamiya)
                .frame(width: 80, height: 80)
                .background(Color.benah.jamiyaTint, in: Circle())
            Text("\(index + 1) of \(pageCount)")
                .benahFont(.captionStrong)
                .foregroundStyle(Color.benah.jamiya)
            Text(point.title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text(point.text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(Space.s24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Rules as a bulleted list.
private struct RuleList: View {
    let rules: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            ForEach(rules, id: \.self) { rule in
                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                    Circle().fill(Color.benah.jamiya).frame(width: 6, height: 6).offset(y: -3)
                        .accessibilityHidden(true)
                    Text(rule).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All the rules on their own sheet: from the terms, and from the ⋯ menu of a Jam'iya.
struct JamiyaRulesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            JamiyaRulesView()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    }
                }
        }
    }
}

/// Every rule, then the rest of the terms with each section folded.
struct JamiyaRulesView: View {
    @State private var openSection: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(JamiyaTerms.rules, id: \.title) { group in
                    VStack(alignment: .leading, spacing: Space.s12) {
                        HStack(spacing: Space.s8) {
                            BenahIconView(group.icon, size: 18).foregroundStyle(Color.benah.jamiya)
                            Text(group.title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                        }
                        RuleList(rules: group.rules)
                    }
                    .benahCard()
                    .padding(.bottom, Space.s12)
                }
                Text("More about Benah").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s8)
                ForEach(Array(JamiyaTerms.sections.enumerated()), id: \.offset) { index, section in
                    sectionRow(index: index, title: section.title, text: section.text)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
        }
        .benahScreenBackground()
        .navigationTitle("Jam'iya rules")
        .navigationBarTitleDisplayMode(.inline)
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
