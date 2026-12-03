// VenueViews.swift
// Choosing the place (Figma row 2): Venue-HostAddsPlaces, Venue-AddAPlace,
// Venue-SuggestAPlace, Venue-MembersVote and PlaceDetails-*.
// Also the cost fields shared with OptionalCostsSetup and Create-PlaceFirst.

import SwiftUI
import UIKit

// MARK: - Cost fields

/// What the person is typing in the cost fields (kept as text until saved).
struct CostDraft: Equatable {
    var label = "Venue"
    var price = ""
    var deposit = ""
    var deadline = LammahDay.calendar.date(byAdding: .day, value: 7, to: .now) ?? .now
    var insurance = ""
    var weighted = true
    var childWeight = 0.5

    init() {}

    init(_ costs: LammahCosts?) {
        guard let costs else { return }
        label = costs.label
        price = costs.venuePrice.plainText
        deposit = costs.deposit?.plainText ?? ""
        if let d = costs.depositDeadline { deadline = d }
        insurance = costs.insurance?.plainText ?? ""
        weighted = costs.split == .weighted
        childWeight = costs.childWeight
    }

    var priceError: String? {
        guard let money = Money(parsing: price), money.fils > 0 else { return "Enter the venue price" }
        return nil
    }

    var depositError: String? {
        guard !deposit.isEmpty else { return nil }
        guard let d = Money(parsing: deposit) else { return "Enter an amount like 60.000" }
        if let p = Money(parsing: price), d > p { return "The deposit is part of the price, so it can't be more" }
        return nil
    }

    var insuranceError: String? {
        guard !insurance.isEmpty else { return nil }
        return Money(parsing: insurance) == nil ? "Enter an amount like 80.000" : nil
    }

    var isValid: Bool { priceError == nil && depositError == nil && insuranceError == nil }

    var costs: LammahCosts? {
        guard isValid, let p = Money(parsing: price) else { return nil }
        let d = deposit.isEmpty ? nil : Money(parsing: deposit)
        let i = insurance.isEmpty ? nil : Money(parsing: insurance)
        return LammahCosts(label: label, venuePrice: p,
                           deposit: (d?.fils ?? 0) > 0 ? d : nil,
                           depositDeadline: (d?.fils ?? 0) > 0 ? deadline : nil,
                           insurance: (i?.fils ?? 0) > 0 ? i : nil,
                           split: weighted ? .weighted : .equal, childWeight: childWeight)
    }
}

struct CostFields: View {
    @Binding var draft: CostDraft
    var showErrors = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            MoneyField(label: "Venue price", text: $draft.price, isRequired: true,
                       error: showErrors ? draft.priceError : nil)
            MoneyField(label: "Booking deposit (optional)", text: $draft.deposit,
                       helper: "Part of the venue price, collected early to book. Usually not refunded.",
                       error: showErrors ? draft.depositError : nil)
            if !draft.deposit.isEmpty {
                DateField(label: "Deposit deadline (if there is a deposit)", date: $draft.deadline)
            }
            MoneyField(label: "Insurance (optional)", text: $draft.insurance,
                       helper: "Held for damage and returned after the Lammah.",
                       error: showErrors ? draft.insuranceError : nil)

            Text("How should it be split?").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            TwoWayPicker(left: "Equal", right: "Weighted", isRight: $draft.weighted)
            VStack(alignment: .leading, spacing: Space.s8) {
                if draft.weighted {
                    KeyValueRow(label: "Adult", value: "1.0 share")
                    KeyValueRow(label: "Child (under 12)", value: "\(CostBreakdown.weightText(draft.childWeight)) share")
                    Text("Weights apply per person attending.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                } else {
                    Text("Everyone attending pays the same share, children included.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .benahCard()
        }
    }
}

/// Name, map link and the "This place costs money" switch.
struct PlaceFields: View {
    @Binding var name: String
    @Binding var mapLink: String
    @Binding var hasCosts: Bool
    @Binding var costs: CostDraft
    var linkHelper = "Paste a map link so everyone can find it."
    var showErrors = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            BenahTextField(label: "Place name", text: $name, placeholder: "Al Rawda Winter Camp", isRequired: true,
                           error: showErrors && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Enter the place name" : nil)
            BenahTextField(label: "Map link (optional)", text: $mapLink, placeholder: "maps.app.goo.gl/…",
                           helper: linkHelper, keyboard: .URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            ToggleCard(title: "This place costs money",
                       subtitle: hasCosts ? "Add the price and how it's shared" : "Turn on to add the price and how it's shared",
                       isOn: $hasCosts)
            if hasCosts {
                CostFields(draft: $costs, showErrors: showErrors)
            }
        }
    }
}

// MARK: - Add / suggest a place

struct PlaceFormView: View {
    enum Mode { case add, suggest }

    let lammah: Lammah
    let mode: Mode

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var name = ""
    @State private var mapLink = ""
    @State private var hasCosts = false
    @State private var costs = CostDraft()
    @State private var showErrors = false

    var body: some View {
        LammahScreen(title: mode == .add ? "Add a place" : "Suggest a place") {
            LammahHeading(title: "Place details")
            PlaceFields(name: $name, mapLink: $mapLink, hasCosts: $hasCosts, costs: $costs, showErrors: showErrors)
        } bottom: {
            Button(mode == .add ? "Save place" : "Add to the vote") { save() }
                .buttonStyle(.benah(.primary))
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !hasCosts || costs.isValid else {
            showErrors = true
            return
        }
        var copy = lammah
        let venue = Venue(id: feed.newId(), name: trimmed, mapLink: mapLink.trimmingCharacters(in: .whitespaces),
                          suggestedBy: feed.currentUserId ?? "", costs: hasCosts ? costs.costs : nil)
        copy.venues.append(venue)
        Task { await feed.save(copy) }
        toasts.show(mode == .add ? "\(trimmed) added" : "\(trimmed) added to the vote")
        navigator.pop()
    }
}

// MARK: - Place details

struct PlaceDetailsView: View {
    let lammah: Lammah
    let venueId: String

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator

    private var venue: Venue? { lammah.venues.first { $0.id == venueId } }

    var body: some View {
        LammahScreen(title: "Place details") {
            if let venue {
                LammahHeading(title: venue.name)

                Text("Location").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                HStack {
                    Text("Map link").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    if venue.mapLink.isEmpty {
                        Text("Not added").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textTertiary)
                    } else if let url = URL(string: venue.mapLink.hasPrefix("http") ? venue.mapLink : "https://\(venue.mapLink)") {
                        Link(venue.mapLink, destination: url)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                            .lineLimit(1)
                    }
                }
                .benahCard()

                Text("Payment").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                VStack(alignment: .leading, spacing: Space.s8) {
                    if let costs = venue.costs {
                        KeyValueRow(label: "Venue price", value: costs.venuePrice.formatted())
                        KeyValueRow(label: "Booking deposit", value: costs.deposit?.formatted() ?? "None")
                        if let deadline = costs.depositDeadline, costs.deposit != nil {
                            KeyValueRow(label: "Deposit deadline", value: LammahDay.shortWithYear(deadline))
                        }
                        KeyValueRow(label: "Insurance", value: costs.insurance?.formatted() ?? "None")
                        KeyValueRow(label: "Split", value: costs.split == .weighted
                                    ? "Weighted · child \(CostBreakdown.weightText(costs.childWeight))" : "Equal")
                        Text(costs.insurance != nil
                             ? "Insurance is held for damage and returned after the Lammah."
                             : costs.deposit == nil ? "Paid in full once the venue is confirmed." : "The deposit is collected first to book the place.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    } else {
                        KeyValueRow(label: "Cost", value: "Free")
                        Text(venue.note.isEmpty ? "Nothing to pay for this place." : venue.note)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .benahCard()

                if lammah.isHost(feed.currentUserId) && lammah.stage == .choosingVenue {
                    Button("Remove place") { remove(venue) }
                        .buttonStyle(.benah(.destructive))
                        .padding(.top, Space.s8)
                }
            } else {
                Text("This place was removed.").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private func remove(_ venue: Venue) {
        var copy = lammah
        copy.venues.removeAll { $0.id == venue.id }
        copy.venueVotes = copy.venueVotes.filter { $0.value != venue.id }
        Task { await feed.save(copy) }
        navigator.pop()
    }
}

// MARK: - Place cards

/// Pin tile + name + "BHD 180.000 total" / "Free".
struct PlaceCard<Footer: View>: View {
    let venue: Venue
    var isHighlighted = false
    var badge: String? = nil
    var isNew = false
    let onDetails: () -> Void
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                IconTile(icon: .pin, tint: isHighlighted ? Color.benah.bgSurface : Color.benah.lammahTint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(venue.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(costLine).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                if let badge {
                    HStack(spacing: 4) {
                        Circle().fill(Color.benah.lammah).frame(width: 5, height: 5)
                        Text(badge).benahFont(.captionStrong).foregroundStyle(Color.benah.lammah)
                    }
                }
                Button(action: onDetails) {
                    BenahIconView(.chevron, size: 14)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Place details")
            }
            footer()
        }
        .padding(Space.s16)
        .background(isHighlighted ? Color.benah.lammahTint : Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(isHighlighted ? Color.benah.lammah : Color.benah.borderDefault, lineWidth: isHighlighted ? 1.5 : 1)
        }
    }

    private var costLine: String {
        var text = venue.costs.map { "\($0.venuePrice.formatted()) total" } ?? "Free"
        if isNew { text += " · just added" }
        return text
    }
}

extension PlaceCard where Footer == EmptyView {
    init(venue: Venue, isHighlighted: Bool = false, badge: String? = nil, isNew: Bool = false,
         onDetails: @escaping () -> Void) {
        self.init(venue: venue, isHighlighted: isHighlighted, badge: badge, isNew: isNew,
                  onDetails: onDetails, footer: { EmptyView() })
    }
}

// MARK: - Choosing places (date confirmed)

struct VenueChoosingView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var isHost: Bool { lammah.isHost(feed.currentUserId) }

    private var confirmedLine: String {
        guard let option = lammah.confirmedOption else { return "The date" }
        return "\(LammahDay.short(option.day)) · \(LammahTime.shortName(option.slot))"
    }

    var body: some View {
        LammahScreen(title: lammah.title, trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            LammahHeading(title: "Where will it be?",
                          subtitle: isHost
                            ? "\(confirmedLine) is confirmed. Add the places you're considering, then let the group vote."
                            : "\(confirmedLine) is confirmed. \(feed.firstName(lammah.hostId)) is adding places, then everyone votes.")
            ForEach(lammah.venues) { venue in
                PlaceCard(venue: venue) { navigator.push(.placeDetails(lammahId: lammah.id, venueId: venue.id)) }
                    .contentShape(Rectangle())
                    .onTapGesture { navigator.push(.placeDetails(lammahId: lammah.id, venueId: venue.id)) }
            }
            if lammah.venues.isEmpty {
                InfoBanner(text: isHost ? "No places yet. Add the first one." : "No places yet.", tone: .info)
            }
            LinkButton(title: isHost ? "+ Add a place" : "+ Suggest a place") {
                navigator.push(.placeForm(lammahId: lammah.id, suggest: !isHost))
            }
        } bottom: {
            if isHost {
                if lammah.venues.count == 1, let only = lammah.venues.first {
                    Button("Go with \(only.name)") { confirm(only) }
                        .buttonStyle(.benah(.primary))
                } else {
                    Button("Start the venue vote") { startVote() }
                        .buttonStyle(.benah(.primary))
                        .disabled(lammah.venues.count < 2)
                }
            }
        }
    }

    private func startVote() {
        var copy = lammah
        copy.stage = .venueVote
        copy.venueVotes = [:]
        Task { await feed.save(copy) }
        toasts.show("Venue vote started")
    }

    private func confirm(_ venue: Venue) {
        var copy = lammah
        copy.confirmedVenueId = venue.id
        copy.stage = .finalCheck
        Task { await feed.save(copy) }
    }
}

// MARK: - Venue vote

struct VenueVoteView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var total: Int { max(lammah.joinedIds.count, 1) }

    private var sortedVenues: [Venue] {
        lammah.venues.sorted { a, b in
            let va = lammah.venueVoteCount(a), vb = lammah.venueVoteCount(b)
            return va != vb ? va > vb : a.addedAt < b.addedAt
        }
    }

    var body: some View {
        LammahScreen(title: lammah.title, trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            LammahHeading(title: "Where will it be?")
            if let option = lammah.confirmedOption {
                Text("\(LammahDay.short(option.day)) · \(LammahTime.describe(option.slot))")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.lammah)
            }
            ForEach(sortedVenues) { venue in
                let votes = lammah.venueVoteCount(venue)
                let mine = lammah.venueVotes[uid] == venue.id
                PlaceCard(venue: venue,
                              isHighlighted: mine,
                              badge: lammah.leadingVenue?.id == venue.id ? "Leading" : nil,
                              isNew: venue.addedAt > Date.now.addingTimeInterval(-86_400) && venue.suggestedBy != lammah.hostId,
                              onDetails: { navigator.push(.placeDetails(lammahId: lammah.id, venueId: venue.id)) }) {
                        HStack(spacing: Space.s12) {
                            VoteBar(fraction: Double(votes) / Double(total))
                            Text("\(votes) of \(total)").benahFont(.captionStrong).foregroundStyle(Color.benah.textPrimary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { vote(for: venue) }
                    .accessibilityAddTraits(mine ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction(named: "Vote for \(venue.name)") { vote(for: venue) }
            }
            LinkButton(title: "+ Suggest another place") {
                navigator.push(.placeForm(lammahId: lammah.id, suggest: true))
            }
            if let myVote = lammah.venueVotes[uid], let venue = lammah.venues.first(where: { $0.id == myVote }) {
                InfoBanner(text: "Your vote: \(venue.name). Tap another place to change it.", tone: .info)
            } else {
                InfoBanner(text: "Tap a place to vote for it.", tone: .info)
            }
        } bottom: {
            if isHost {
                Button(lammah.leadingVenue.map { "Confirm \($0.name)" } ?? "Confirm a place") {
                    if let lead = lammah.leadingVenue { confirm(lead) }
                }
                .buttonStyle(.benah(.primary))
                .disabled(lammah.leadingVenue == nil)
            }
        }
    }

    private func vote(for venue: Venue) {
        var copy = lammah
        copy.venueVotes[uid] = venue.id
        Task { await feed.save(copy) }
    }

    private func confirm(_ venue: Venue) {
        var copy = lammah
        copy.confirmedVenueId = venue.id
        copy.stage = .finalCheck
        Task { await feed.save(copy) }
        toasts.show("\(venue.name) confirmed")
    }
}
