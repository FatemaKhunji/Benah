// AdminGroupActivity.swift
// Task X2 (Sarah Aljannusani, 28 Dec): "What's happening" on the admin's group page, so an
// admin who puts a group Under review can actually see what goes on in it. Read only: it
// shows what the group already saves, and changes nothing in Jam'iya, Lammah or Qattah.
//
//   Jam'iya · each payment: who paid whom, how, which round, and the answer
//   Qattah  · each receipt: who paid, how much, and cash the host marked
//   Lammah  · where the plan is: who gave their days, who voted, who hasn't answered
//
// While the group is under review, what happened since the review started is marked New.

import SwiftUI

/// One line in "What's happening".
struct AdminGroupEvent: Identifiable, Hashable {
    let id: String
    let date: Date?
    let text: String
    let detail: String
    let icon: BenahIcon
    var isWarning = false
}

enum AdminGroupActivity {
    /// Newest first, at most `limit` lines. `name` turns a user id into a name.
    static func events(for group: AdminGroup, receipts: [PaymentRecord],
                       name: (String) -> String, limit: Int = 12) -> [AdminGroupEvent] {
        var items: [AdminGroupEvent] = []
        switch group.source {
        case .jamiya(let j):
            for p in (j.payments ?? [:]).values {
                let payer = name(p.payerId), receiver = name(p.receiverId)
                switch p.kind {
                case .forgiven:
                    items.append(AdminGroupEvent(id: p.id, date: p.answeredAt ?? p.sentAt,
                                                 text: "\(receiver) let \(name(p.memberId))'s debt go",
                                                 detail: "Round \(p.round)", icon: .check))
                default:
                    let answer: String = switch p.status {
                    case .sent: "waiting for \(receiver) to confirm"
                    case .confirmed: "confirmed"
                    case .rejected: "\(receiver) said it didn't arrive"
                    }
                    let what = p.kind == .cover ? "\(payer) covered \(name(p.memberId)), paid \(receiver)"
                        : p.kind == .repayment ? "\(payer) repaid \(receiver)" : "\(payer) paid \(receiver)"
                    items.append(AdminGroupEvent(id: p.id, date: p.answeredAt ?? p.sentAt, text: what,
                                                 detail: "Round \(p.round) · \(p.method.title) · \(answer)",
                                                 icon: p.status == .rejected ? .alert : .banknote,
                                                 isWarning: p.status == .rejected))
                }
            }
            let invited = j.invitedIds ?? []
            if !invited.isEmpty {
                items.append(AdminGroupEvent(id: "invited", date: nil,
                                             text: "\(invited.count) invited, not answered yet",
                                             detail: invited.map(name).joined(separator: ", "), icon: .send))
            }
            if j.status == .waiting {
                items.append(AdminGroupEvent(id: "places", date: nil,
                                             text: "Waiting for members: \(j.memberIds.count - invited.count) of \(j.memberCount) joined",
                                             detail: "No payments until it starts", icon: .users))
            }
        case .qattah:
            for r in receipts where r.status != .failed {
                let how: String = switch r.method {
                case .cash: "Cash, marked by the host"
                case .applePay: "Apple Pay"
                case .benefitPay: "BenefitPay"
                case .card: "Card"
                case .bankTransfer: "Bank transfer"
                }
                items.append(AdminGroupEvent(id: r.id, date: r.createdAt,
                                             text: "\(name(r.payerId)) paid \(r.amount.formatted())",
                                             detail: how, icon: .banknote))
            }
        case .lammah(let l):
            let joined = l.participantIds.filter { !l.invitedIds.contains($0) }
            items.append(AdminGroupEvent(id: "days", date: nil,
                                         text: "\(l.availability.count) of \(joined.count) gave their days",
                                         detail: stageText(l.stage), icon: .calendar))
            if !l.dateVotes.isEmpty {
                items.append(AdminGroupEvent(id: "votes", date: nil,
                                             text: "\(l.dateVotes.count) voted for a date",
                                             detail: l.dateVotes.keys.map(name).sorted().joined(separator: ", "), icon: .vote))
            }
            if !l.invitedIds.isEmpty {
                items.append(AdminGroupEvent(id: "invited", date: nil,
                                             text: "\(l.invitedIds.count) invited, not answered yet",
                                             detail: l.invitedIds.map(name).joined(separator: ", "), icon: .send))
            }
        }
        // Dated lines newest first, then the "where it is now" lines.
        let dated = items.filter { $0.date != nil }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return Array(dated.prefix(limit)) + items.filter { $0.date == nil }
    }

    static func stageText(_ stage: Lammah.Stage) -> String {
        switch stage {
        case .collectingAvailability: "Collecting days"
        case .dateVote: "Voting on a date"
        case .venueVote: "Voting on a place"
        case .confirmed: "Date and place fixed"
        case .completed: "Finished"
        }
    }
}

/// The section on AdminGroupDetailView.
struct AdminGroupActivitySection: View {
    let group: AdminGroup
    let reviewStarted: Date?
    var isLoadingNames = false
    let name: (String) -> String

    @Environment(AppSession.self) private var session
    @State private var receipts: [PaymentRecord] = []
    /// Only a Qattah has receipts to read; the others already have everything.
    @State private var receiptsLoad = AdminLoad.loading
    private var isLoading: Bool { isLoadingNames || (group.module == .qattah && receiptsLoad == .loading) }
    private var failed: Bool { group.module == .qattah && receiptsLoad == .failed }

    var body: some View {
        let events = AdminGroupActivity.events(for: group, receipts: receipts, name: name)
        Section {
            if isLoading {
                AdminTimelineSkeleton().adminCardRow()
            } else if failed {
                Text("Couldn't load what's happening. Go back and open this page again.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            } else if events.isEmpty {
                // Nothing to show yet: say when it started, so the page isn't just empty.
                Label {
                    Text("Nothing has happened yet. \(group.name) was created on \(group.createdAt.formatted(.dateTime.day().month(.abbreviated).year())).")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                } icon: {
                    Image(systemName: "hourglass").foregroundStyle(Color.benah.info)
                }
                .padding(Space.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.infoTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .adminCardRow()
            }
            // One card with a timeline: newest at the top.
            if !isLoading, !failed, !events.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        row(event, isLast: index == events.count - 1)
                    }
                }
                .benahCard()
                .adminCardRow()
            }
        } header: {
            Text("What's happening")
        } footer: {
            if let reviewStarted {
                Text("Under review since \(reviewStarted.formatted(.dateTime.day().month(.abbreviated).hour().minute())). What happened since then is marked New.")
            } else {
                Text("Read only. Nothing here changes the group.")
            }
        }
        .task(id: group.id) {
            guard group.module == .qattah else { return }
            do {
                let all = try await session.store.list(PaymentRecord.self, in: FirestorePath.payments,
                                                       whereField: "groupId", equals: group.id)
                receipts = all.filter { $0.module == .qattah }
                receiptsLoad = .loaded
            } catch {
                // Keep what's already on screen if only a later read fails.
                if !Task.isCancelled, receiptsLoad == .loading { receiptsLoad = .failed }
            }
        }
    }

    private func row(_ event: AdminGroupEvent, isLast: Bool) -> some View {
        let isNew = event.date.map { d in reviewStarted.map { d > $0 } ?? false } ?? false
        let color = event.isWarning ? Color.benah.danger : event.date == nil ? Color.benah.textTertiary : group.module.color
        return TimelineRow(isDone: true, isLast: isLast, color: color) {
            VStack(alignment: .leading, spacing: Space.s4) {
                HStack(spacing: Space.s8) {
                    BenahIconView(event.icon, size: 14).foregroundStyle(color)
                    Text(event.text)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                Text(event.detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                HStack(spacing: Space.s8) {
                    if let date = event.date {
                        TimelineChip(text: date.formatted(.relative(presentation: .named)),
                                     color: Color.benah.textSecondary, tint: Color.benah.bgSunken)
                    }
                    if isNew {
                        TimelineChip(text: "New", color: Color.benah.danger, tint: Color.benah.dangerTint)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opened from a report about the group: what's happening in it and, while new people can
/// still get in, the button to put it under review.
struct AdminGroupReviewView: View {
    let group: AdminGroup
    let names: [String: AppUser]

    @Environment(AppSession.self) private var session
    @State private var review: GroupReview?
    /// Until we know whether it's under review, there's no "Put under review" button.
    @State private var reviewChecked = false
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?

    var body: some View {
        List {
            Section {
                AdminHeader(overline: review != nil ? "Under review" : reviewChecked && group.takesNewPeople ? "Not under review" : "Group activity", title: group.name)
                    .adminListHeaderRow()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: "checkmark.circle").foregroundStyle(Color.benah.success)
            }
            if !reviewChecked, group.takesNewPeople {
                Section {
                    AdminCardSkeleton().adminCardRow()
                    SkeletonBlock(height: 52, cornerRadius: 16)
                        .adminCardRow()
                        .adminSkeletonLabel()
                }
            } else if review != nil || group.takesNewPeople {
                Section {
                    Label {
                        Text(review.map { "Under review since \($0.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())). \(group.reviewEffect)" }
                             ?? group.reviewEffect)
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textPrimary)
                    } icon: {
                        Image(systemName: "checkmark.shield").foregroundStyle(Color.benah.info)
                    }
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.infoTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .adminCardRow()
                    Button { Task { await toggle() } } label: {
                        if isWorking { ProgressView() } else {
                            Label(review == nil ? "Put under review" : "End the review",
                                  systemImage: review == nil ? "checkmark.shield" : "xmark.shield")
                        }
                    }
                    .adminActionButton(review == nil ? .primary : .secondary)
                    .disabled(isWorking)
                }
            }
            AdminGroupActivitySection(group: group, reviewStarted: review?.createdAt) { names[$0]?.fullName ?? "Someone who left Benah" }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: group.id) {
            do {
                for try await item in session.store.listen(GroupReview.self, at: FirestorePath.groupReview(group.id)) {
                    review = item
                    reviewChecked = true
                }
            } catch { reviewChecked = true }
        }
    }

    static func endedText(_ group: AdminGroup) -> String {
        group.takesNewPeople ? "The review ended. People can join again." : "The review ended."
    }

    private func toggle() async {
        guard let service = session.adminService else { return }
        let starting = review == nil
        guard await AdminService.confirmWithFaceID(starting ? "Put \(group.name) under review" : "End the review of \(group.name)") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            if starting { try await service.startReview(of: group) } else { try await service.endReview(of: group) }
            done = starting ? "Under review. The members were told." : Self.endedText(group)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
