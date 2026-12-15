// JamiyaTermsView.swift
// The terms sheet shown before creating or joining a Jam'iya:
// 4 key points with icons, the full terms folded underneath, and "Agree and …" at the bottom.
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

/// Option C3: one key point per card, swiped or stepped through with "Next";
/// the last card's button is "Agree and create / join". Full terms open on their own page.
struct JamiyaTermsSheet: View {
    let purpose: JamiyaTerms.Purpose
    let onAgree: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var showFullTerms = false

    private var points: [(icon: BenahIcon, title: String, text: String)] { JamiyaTerms.keyPoints(for: purpose) }
    private var isLast: Bool { page == points.count - 1 }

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
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 6) {
                    ForEach(0..<points.count, id: \.self) { index in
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
                    Button("Read the full terms") { showFullTerms = true }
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
            .navigationDestination(isPresented: $showFullTerms) { JamiyaFullTermsView() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func card(_ point: (icon: BenahIcon, title: String, text: String), index: Int) -> some View {
        VStack(spacing: Space.s16) {
            BenahIconView(point.icon, size: 34)
                .foregroundStyle(Color.benah.jamiya)
                .frame(width: 80, height: 80)
                .background(Color.benah.jamiyaTint, in: Circle())
            Text("\(index + 1) of \(points.count)")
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

/// All the terms, each section folded.
struct JamiyaFullTermsView: View {
    @State private var openSection: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(JamiyaTerms.sections.enumerated()), id: \.offset) { index, section in
                    sectionRow(index: index, title: section.title, text: section.text)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
        }
        .benahScreenBackground()
        .navigationTitle("Full terms")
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
