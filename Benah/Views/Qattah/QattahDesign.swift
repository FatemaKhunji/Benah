// QattahDesign.swift
// The pieces every Qattah page shares, so they look the same:
//   • QattahHero:      icon, title and one line, centred at the top of a page
//   • QattahBar:       how much is in
//   • PeopleCircles:   the initials of the first three people, "+5"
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

/// How much of the total (or target) is in.
struct QattahBar: View {
    let percent: Int

    var body: some View {
        Capsule()
            .fill(Color.benah.bgSunken)
            .overlay {
                GeometryReader { space in
                    Capsule()
                        .fill(Color.benah.qattahSolid)
                        .frame(width: space.size.width * Double(percent) / 100)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true) // the amounts are written on the card
    }
}

/// The first three people's initials, overlapping, then "+5" for the rest.
struct PeopleCircles: View {
    let ids: [String]

    private var shown: [String] { Array(ids.prefix(3)) }

    var body: some View {
        HStack(spacing: -6) {
            ForEach(shown, id: \.self) { id in
                // Empty until the name is loaded.
                ring { AvatarView(initials: MemberNames.shared.names[id]?.initials ?? "", size: .small) }
            }
            if ids.count > shown.count {
                ring {
                    Text("+\(ids.count - shown.count)")
                        .benahFont(.labelS)
                        .foregroundStyle(Color.benah.textSecondary)
                        .minimumScaleFactor(0.7)
                        .frame(width: 24, height: 24)
                        .background(Color.benah.bgSunken, in: Circle())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ids.count == 1 ? "1 participant" : "\(ids.count) participants")
    }

    /// The card's colour around each circle, so they stay apart.
    private func ring<Circled: View>(@ViewBuilder _ circle: () -> Circled) -> some View {
        circle()
            .padding(2)
            .background(Color.benah.bgSurface, in: Circle())
    }
}

// MARK: - Mistakes (the same look as BenahTextField's error)

/// Red text under a field: what's wrong. Nothing when `text` is nil.
struct QattahFieldError: View {
    let text: String?

    var body: some View {
        if let text {
            HStack(alignment: .top, spacing: 6) {
                BenahIconView(.alert, size: 14)
                Text(text).benahFont(.caption)
            }
            .foregroundStyle(Color.benah.danger)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Error: \(text)")
        }
    }
}

extension View {
    /// Red border around a field or card with a mistake.
    func qattahErrorBorder(_ isWrong: Bool, radius: CGFloat = Radius.md) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.benah.danger, lineWidth: 1.5)
                .opacity(isWrong ? 1 : 0)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.15), value: isWrong)
    }
}
