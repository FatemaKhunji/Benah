// LammahChosenPlaceCard.swift
// Task: L7 · Place first
//
// Place first: the place is already chosen, so it shows while dates are being collected and
// voted on (as the agreed date shows while a people-first Lammah chooses its place).
// Tap it for the place's details. Shows nothing for people first.

import SwiftUI

struct LammahChosenPlaceCard: View {
    let lammah: Lammah

    var body: some View {
        if lammah.approach == .placeFirst, let venue = lammah.confirmedVenue {
            NavigationLink {
                LammahPlaceDetailsView(lammah: lammah, venue: venue)
            } label: {
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .pin, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text([venue.lammahCostText, venue.area].filter { !$0.isEmpty }.joined(separator: " · "))
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: Space.s8)
                    BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
                }
                .contentShape(Rectangle())
                .benahCard()
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Place details")
        }
    }
}
