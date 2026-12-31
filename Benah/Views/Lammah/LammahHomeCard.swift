// LammahHomeCard.swift
// Task: L1 · Lammah list
//
// The list on the Lammah tab, drawn as a timeline: a thin line down the side with a dot at
// each section (the chosen day, Planning, Upcoming, Completed), and one card per Lammah.

import SwiftUI

// MARK: - What the card says

extension Lammah {
    /// The grey line under the name: the day and place once everything is set, what is happening
    /// before that.
    func homeStatus(for userId: String?) -> String {
        if isCancelled { return "Cancelled" }
        // Only the day and place once nothing is left to answer.
        if let when = confirmedWhenText, isFinalised || isOver || stage == .completed {
            return [when, confirmedVenue?.name].compactMap { $0 }.joined(separator: " · ")
        }
        // The day may be set while the place or the children question is still open.
        let place = confirmedDate == nil ? nil : confirmedVenue?.name
        return [confirmedDate?.lammahShortDay, place, stepText(for: userId)].compactMap { $0 }.joined(separator: " · ")
    }

    private func stepText(for userId: String?) -> String {
        switch stage {
        case .collectingAvailability:
            return "\(answeredAvailabilityCount) of \(memberCount) shared free days"
        case .dateVote:
            if !isDateVoteClosed, let userId, waitingForDateVote.contains(userId) { return "Your vote is needed" }
            let voters = memberIds.filter(votesOnDate)
            return "\(voters.filter { hasVotedOnDate($0) }.count) of \(voters.count) voted"
        case .venueVote:
            guard isVenueVoteOpen else {
                return isHost(userId) ? "Add places to vote on" : "Waiting for places to vote on"
            }
            if let userId, waitingForVenueVote.contains(userId) { return "Your vote is needed" }
            return "\(askedToVoteIds.filter { hasVotedOnVenue($0) }.count) of \(askedToVoteIds.count) voted on a place"
        case .confirmed, .completed:
            let answered = memberIds.filter { attendance?[$0] != nil }.count
            return "\(answered) of \(memberCount) answered about children"
        }
    }
}

// MARK: - Card

/// The day (once everything is set), the name, where it stands and who is in it.
struct LammahHomeCard: View {
    let lammah: Lammah
    let myId: String?
    /// Off while planning, when the day can still change or isn't there yet.
    let showsDay: Bool

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                if showsDay, let day = lammah.confirmedDate {
                    LammahDayTile(day: day, isMine: true)
                        .accessibilityHidden(true) // the day is written next to it
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(lammah.title)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        if lammah.isHost(myId) { HostMark(color: Color.benah.lammah) }
                        MuteMark(groupId: lammah.id, color: Module.lammah.muteMarkColor)
                    }
                    Text(lammah.homeStatus(for: myId))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s8)
                BenahIconView(.chevron, size: 14)
                    .foregroundStyle(Color.benah.textTertiary)
            }
            PeopleCircles(ids: lammah.memberIds)
                .padding(.leading, -2) // the ring around the first circle
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: shape)
        .overlay { shape.strokeBorder(Color.benah.borderDefault, lineWidth: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Timeline

/// The line down the side and the dots on it. The dots start where everything else on the page
/// starts (the title and the week strip), and the headings and cards sit to their right.
enum LammahTimeline {
    static let dotSize: CGFloat = 8
    /// How far the headings and cards move in to make room for the dots.
    static let inset: CGFloat = dotSize + Space.s12
    /// The middle of the line, measured from the cards' left edge.
    static let x: CGFloat = dotSize / 2 - inset
    static let headerHeight: CGFloat = 24
}

/// "● Planning            3"
struct LammahTimelineHeader: View {
    let title: String
    /// nil = no number at the end.
    let count: Int?

    var body: some View {
        HStack {
            Text(title)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
            Spacer(minLength: Space.s8)
            if let count {
                Text("\(count)")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: LammahTimeline.headerHeight)
        .overlay(alignment: .leading) {
            Circle()
                .fill(Color.benah.lammah)
                .frame(width: LammahTimeline.dotSize, height: LammahTimeline.dotSize)
                .offset(x: LammahTimeline.x - LammahTimeline.dotSize / 2)
        }
    }
}

extension View {
    /// Draws the line beside a stack of sections, starting at the first dot, and moves the
    /// sections in to make room for it.
    func lammahTimelineLine(isShown: Bool) -> some View {
        background(alignment: .leading) {
            Rectangle()
                .fill(Color.benah.borderDefault)
                .frame(width: 2)
                .padding(.top, LammahTimeline.headerHeight / 2)
                .offset(x: LammahTimeline.x - 1)
                .opacity(isShown ? 1 : 0)
                .accessibilityHidden(true)
        }
        .padding(.leading, isShown ? LammahTimeline.inset : 0)
    }
}
