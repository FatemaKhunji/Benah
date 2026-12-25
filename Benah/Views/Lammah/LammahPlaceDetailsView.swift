// LammahPlaceDetailsView.swift
// Figma: PlaceDetails-AlRawdaWinterCamp, PlaceDetails-JawBeachCamp, PlaceDetails-FamilyMajlis
//        (_GhufranShehab_202406259)
// Task: L7 · Places
//
// One place: its map link, area, notes, who suggested it, what it costs and how many votes it has.

import SwiftUI

extension Venue {
    /// "Free" or "BHD 180.000".
    var lammahCostText: String { cost.map { $0.price.formatted() } ?? "Free" }

    /// A link that opens in Maps or the browser, or nil when the text isn't a usable link.
    var lammahMapURL: URL? {
        let text = mapLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let full = text.contains("://") ? text : "https://\(text)"
        guard let url = URL(string: full), url.host != nil else { return nil }
        return url
    }
}

struct LammahPlaceDetailsView: View {
    let lammah: Lammah
    let venue: Venue

    private var names: MemberNames { MemberNames.shared }

    private var voters: [String] {
        lammah.venueVoteCounts.first { $0.venue.id == venue.id }?.voterIds ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                detailsCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s32)
        }
        .benahScreenBackground()
        .navigationTitle("Place details")
        .navigationBarTitleDisplayMode(.inline)
        .task { await names.load([venue.suggestedBy] + voters, from: session.store) }
    }

    @Environment(AppSession.self) private var session

    // MARK: - Pieces

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            LammahIconTile(icon: .pin, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(venue.name)
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if !venue.area.isEmpty {
                    Text(venue.area).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                }
                if venue.suggestedBy != lammah.hostId {
                    Text("Suggested by \(names.name(venue.suggestedBy))")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                HStack(spacing: Space.s8) {
                    if lammah.confirmedVenueId == venue.id { StatusBadge("Chosen", tone: .success) }
                    StatusBadge(venue.lammahCostText, tone: venue.cost == nil ? .neutral : .lammah)
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
    }

    /// Everything about the place in one box, with a line between the parts.
    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            if let url = venue.lammahMapURL {
                mapRow(url)
                Divider()
            }
            if !venue.notes.isEmpty {
                notesSection
                Divider()
            }
            costSection
            if lammah.isVenueVoteOpen || lammah.confirmedVenueId == venue.id {
                Divider()
                votesSection
            }
        }
        .benahCard()
    }

    private func mapRow(_ url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: Space.s12) {
                BenahIconView(.link, size: 18).foregroundStyle(Color.benah.brandNavy)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open in maps").benahFont(.bodyMStrong).foregroundStyle(Color.benah.brandNavy)
                    Text(venue.mapLink).benahFont(.caption).foregroundStyle(Color.benah.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Open \(venue.name) in maps")
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("About this place").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            Text(venue.notes).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var costSection: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Cost").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            if let cost = venue.cost {
                InfoRow(label: "Price", value: cost.price.formatted())
                if let deposit = cost.deposit {
                    InfoRow(label: "Booking deposit", value: deposit.formatted())
                    if let deadline = cost.depositDeadline {
                        InfoRow(label: "Deposit due", value: deadline.lammahShortDay)
                    }
                }
                if let insurance = cost.insurance {
                    InfoRow(label: "Insurance (returned)", value: insurance.formatted())
                }
                InfoRow(label: "Split", value: cost.split == .equal ? "Equal shares" : "Adult 1.0 · Child 0.5")
            } else {
                Text("No shared cost").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private var votesSection: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("\(voters.count) \(voters.count == 1 ? "vote" : "votes")")
                .benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            if voters.isEmpty {
                Text("Nobody has voted for this place yet.").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            } else {
                ForEach(voters, id: \.self) { id in
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: names.name(id).initials)
                        Text(names.name(id)).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}
