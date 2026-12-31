// GroupTermsView.swift
// The rules of a Jam'iya, a Lammah or a Qattah, shown the first time someone creates or joins one:
// one or two key points with icons, then the rules that matter most with "Agree and …" and "Decline".
// GroupRulesView has all the rules (also in the ⋯ menu of a group).
// The words are in JamiyaTermsView.swift, LammahTerms.swift and QattahTerms.swift.

import SwiftUI

/// The words for one module.
struct GroupTerms {
    enum Purpose { case create, join }
    typealias Point = (icon: BenahIcon, title: String, text: String)
    typealias Rules = (icon: BenahIcon, title: String, rules: [String])
    typealias Section = (title: String, text: String)

    /// The first cards. Only what the last card (`mustKnow`) doesn't say.
    let create: [Point]
    let join: [Point]
    /// The last card, just before agreeing.
    let mustKnow: [String]
    let rules: [Rules]
    let sections: [Section]

    static func of(_ module: Module) -> GroupTerms {
        switch module {
        case .jamiya: JamiyaTerms.all
        case .lammah: LammahTerms.all
        case .qattah: QattahTerms.all
        }
    }
}

/// One key point per card, swiped or stepped through with "Next";
/// the last card lists the main rules, with "Agree and create / join" and "Decline".
/// All the rules open on their own sheet.
/// Agreed to once per account for each module (`AppSession.hasAcceptedTerms(for:)`).
struct GroupTermsSheet: View {
    let module: Module
    let purpose: GroupTerms.Purpose
    let onAgree: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var showFullTerms = false

    private var terms: GroupTerms { .of(module) }
    private var points: [GroupTerms.Point] { purpose == .create ? terms.create : terms.join }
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
                            .fill(index == page ? module.color : Color.benah.borderStrong)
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
                            Task { await session.recordTermsAccepted(for: module) }
                            onAgree()
                        } else if reduceMotion {
                            page += 1
                        } else {
                            withAnimation(.snappy) { page += 1 }
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    if isLast {
                        Button("Decline") { dismiss() }.buttonStyle(.benah(.destructive))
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
            .sheet(isPresented: $showFullTerms) { GroupRulesSheet(module: module) }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var rulesCard: some View {
        // Scrolls only when the text is too big for the card.
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("\(pageCount) of \(pageCount)")
                    .benahFont(.captionStrong)
                    .foregroundStyle(module.color)
                Text("Do you accept the rules?")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                RuleList(rules: terms.mustKnow, color: module.color)
            }
            .padding(Space.s24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func card(_ point: GroupTerms.Point, index: Int) -> some View {
        VStack(spacing: Space.s16) {
            BenahIconView(point.icon, size: 34)
                .foregroundStyle(module.color)
                .frame(width: 80, height: 80)
                .background(module.tint, in: Circle())
            Text("\(index + 1) of \(pageCount)")
                .benahFont(.captionStrong)
                .foregroundStyle(module.color)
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
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            ForEach(rules, id: \.self) { rule in
                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                    Circle().fill(color).frame(width: 6, height: 6).offset(y: -3)
                        .accessibilityHidden(true)
                    Text(rule).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// All the rules on their own sheet: from the terms, and from a group's ⋯ menu.
struct GroupRulesSheet: View {
    let module: Module

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GroupRulesView(module: module)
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
struct GroupRulesView: View {
    let module: Module

    @State private var openSection: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(GroupTerms.of(module).rules, id: \.title) { group in
                    VStack(alignment: .leading, spacing: Space.s12) {
                        HStack(spacing: Space.s8) {
                            BenahIconView(group.icon, size: 18).foregroundStyle(module.color)
                            Text(group.title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                        }
                        RuleList(rules: group.rules, color: module.color)
                    }
                    .benahCard()
                    .padding(.bottom, Space.s12)
                }
                Text("More about Benah").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s8)
                ForEach(Array(GroupTerms.of(module).sections.enumerated()), id: \.offset) { index, section in
                    sectionRow(index: index, title: section.title, text: section.text)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.vertical, Space.s16)
        }
        .benahScreenBackground()
        .navigationTitle("\(module.displayName) rules")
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
