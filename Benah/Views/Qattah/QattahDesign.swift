// QattahDesign.swift
// The pieces every Qattah page shares, so they look the same:
//   • QattahHero:      icon, title and one line, centred at the top of a page
//   • QattahProgress:  the bar with %, a circle per person, "2 of 4 paid"
//   • QattahCardTitle: the title (and a count) at the top of a card
//   • QattahValueRow:  a label with a value on the right

import SwiftUI

struct QattahHero: View {
    let icon: BenahIcon
    let title: String
    let subtitle: String
    var color = Color.benah.qattah
    var tint = Color.benah.qattahTint

    var body: some View {
        VStack(spacing: Space.s8) {
            BenahIconView(icon, size: 26)
                .foregroundStyle(color)
                .frame(width: 56, height: 56)
                .background(tint, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

struct QattahCardTitle: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack {
            Text(title)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let count {
                Text("\(count)")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct QattahValueRow: View {
    let label: String
    let value: String
    /// The amount that matters on the card: bigger, in the Qattah colour.
    var isMain = false

    var body: some View {
        HStack {
            Text(label)
                .benahFont(isMain ? .bodyMStrong : .bodyM)
                .foregroundStyle(isMain ? Color.benah.textPrimary : Color.benah.textSecondary)
            Spacer()
            Text(value)
                .benahFont(isMain ? .title2 : .bodyM)
                .foregroundStyle(isMain ? Color.benah.qattah : Color.benah.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How much is in and who has paid. No bar when there is no goal (flexible collection).
struct QattahProgress: View {
    let qattah: Qattah

    var body: some View {
        if let percent = qattah.fundedPercent {
            HStack(spacing: Space.s12) {
                ProgressView(value: Double(percent), total: 100)
                    .tint(Color.benah.qattahSolid)
                    .accessibilityHidden(true)
                Text("\(percent)%")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        HStack(spacing: Space.s8) {
            PaidCircles(done: qattah.peopleDone.count, total: qattah.peopleCounted.count)
            Spacer(minLength: Space.s8)
            Text(qattah.peopleText)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }
}

/// A tick for each person who paid, then a person for each who hasn't (6 circles at most).
private struct PaidCircles: View {
    let done: Int
    let total: Int

    private var shown: Int { total > 6 ? 5 : total }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<shown, id: \.self) { index in
                let paid = index < done
                BenahIconView(paid ? .check : .user, size: 13)
                    .foregroundStyle(paid ? Color.benah.qattah : Color.benah.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(paid ? Color.benah.qattahTint : Color.benah.bgCanvas, in: Circle())
            }
            if total > shown {
                Text("+\(total - shown)")
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .accessibilityHidden(true) // the count is written next to them
    }
}
