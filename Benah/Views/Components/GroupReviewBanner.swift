// GroupReviewBanner.swift
// Task X2 (Sarah Aljannusani): "Under review" at the top of a running group with a problem.
//
// An administrator can put a group under review (Admin → Groups → a group → Group controls).
// While it is, nobody new can join or accept an invitation, and the members see this
// banner. Payments, turns and history carry on as usual. It listens live, so it appears
// and goes away by itself.

import SwiftUI

struct GroupReviewBanner: View {
    let groupId: String
    /// False for a running Jam'iya: nobody can join it anyway, so the banner doesn't say so.
    var takesNewPeople = true

    @Environment(AppSession.self) private var session
    @State private var review: GroupReview?

    var body: some View {
        Group {
            if review != nil {
                HStack(alignment: .top, spacing: Space.s12) {
                    BenahIconView(.shield, size: 18)
                        .foregroundStyle(Color.benah.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Under review")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(takesNewPeople
                             ? "The Benah team is looking at this group. Nobody new can join for now. Your payments work as usual."
                             : "The Benah team is looking at this group. Your payments and turns work as usual.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(Space.s12)
                .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s4)
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: groupId) {
            do {
                for try await item in session.store.listen(GroupReview.self, at: FirestorePath.groupReview(groupId)) {
                    review = item
                }
            } catch {
                review = nil
            }
        }
    }
}
