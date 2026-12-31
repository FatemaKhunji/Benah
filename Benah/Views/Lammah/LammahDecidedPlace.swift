// LammahDecidedPlace.swift
// People can join a Lammah at any time before it happens, also after the date or place was
// decided without them. The invitation and the join code preview both use these, so whoever
// joins late first sees what was decided and what is left for them to do.

import SwiftUI

extension Lammah {
    /// What I'll be asked to do once I join.
    var nextStepAfterJoining: String {
        switch stage {
        case .collectingAvailability: "You'll pick the days you're free."
        case .dateVote: timeVoteDay != nil ? "You'll vote on the time." : "You'll vote on a date."
        case .venueVote: isVenueVoteOpen ? "You'll vote on the place." : "The place is being chosen."
        case .confirmed, .completed: "The date and place are set. You'll only say if you're bringing children."
        }
    }
}

/// Everything about the place that was decided: its area, map link, notes and costs, and the extras.
struct LammahDecidedPlace: View {
    let lammah: Lammah
    let venue: Venue

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if !venue.area.isEmpty {
                Text(venue.area).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            if let url = venue.lammahMapURL {
                Link(destination: url) {
                    Text("Open in maps")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.brandNavy)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Open \(venue.name) in maps")
            }
            if !venue.notes.isEmpty {
                Text(venue.notes)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let cost = venue.cost {
                InfoRow(label: "Price", value: cost.price.formatted())
                if let deposit = cost.deposit {
                    InfoRow(label: "Booking deposit", value: deposit.formatted())
                }
                if let insurance = cost.insurance {
                    InfoRow(label: "Insurance (returned)", value: insurance.formatted())
                }
                InfoRow(label: "Split", value: cost.split == .equal ? "Equal shares" : "Adult 1.0 · Child 0.5")
            }
            ForEach(lammah.optionalCosts) { item in
                InfoRow(label: item.isShared ? item.title : "\(item.title) (optional)",
                        value: item.amount.formatted() + (item.isShared ? "" : " each"))
            }
            if !lammah.hasCosts {
                // People first: the host adds the costs after the place is chosen.
                Text(lammah.approach == .placeFirst || lammah.costsSetUpAt != nil ? "No shared cost" : "No cost added yet")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
