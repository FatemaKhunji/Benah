// LammahDecidedPlace.swift
// People can join a Lammah at any time before it happens, also after the date or place was
// decided without them. The invitation and the join code preview both use these, so whoever
// joins late first sees what was decided and what is left for them to do.

import SwiftUI

/// The top of the invitation, also used by the join code page so both look the same:
/// the icon, the title, who it's from, and what is known so far.
struct LammahInvitationInfo: View {
    let lammah: Lammah
    let overline: String
    /// Hidden for someone who can't join (already in, or it has happened).
    var showsNextStep = true

    var body: some View {
        LammahIconTile(size: 56)
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(overline)
                .benahFont(.overline)
                .foregroundStyle(Color.benah.lammah)
            Text(lammah.title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("From \(MemberNames.shared.name(lammah.hostId))")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }

        VStack(alignment: .leading, spacing: Space.s12) {
            // The host's details sit with the rest of the information.
            if !lammah.description.isEmpty {
                infoRow(.info, lammah.description)
            }
            // What has been decided so far, so someone joining late sees it.
            if let when = lammah.confirmedWhenText {
                infoRow(.calendar, "Date decided: \(when)")
            } else if let range = lammah.dateRangeText {
                infoRow(.calendar, lammah.stage == .dateVote ? "Dates to vote on: \(range)" : "Could happen \(range)")
            }
            if let venue = lammah.confirmedVenue {
                infoRow(.pin, "Place decided: \(venue.name)")
                LammahDecidedPlace(lammah: lammah, venue: venue)
                    .padding(.leading, 24 + Space.s12) // under the text of the rows above
            } else {
                infoRow(.pin, "Place not decided yet")
            }
            if showsNextStep {
                infoRow(.vote, lammah.nextStepAfterJoining)
            }
        }
        .benahCard()
    }

    private func infoRow(_ icon: BenahIcon, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(icon, size: 18)
                .foregroundStyle(Color.benah.lammah)
                .frame(width: 24)
            Text(text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary)
        }
    }
}

/// A white card with a title and one person per row.
struct LammahNamesCard: View {
    let title: String
    let ids: [String]

    @Environment(AppSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text(title)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(ids, id: \.self) { id in
                HStack(spacing: Space.s12) {
                    AvatarView(initials: MemberNames.shared.name(id).initials)
                    Text(MemberNames.shared.display(id, me: session.currentUser?.id))
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .benahCard()
    }
}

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
