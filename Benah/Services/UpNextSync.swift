// UpNextSync.swift
// Keeps the "Up next" widget's summary up to date while someone is signed in.
//
// 📘 Learning note: how the widget gets its data
// The widget can't use Firebase itself. Instead the app listens to the user's
// Jam'iyas, Lammahs and Qattahs (like Home does), works out the next step in each
// module (UpNextBuilder below), and saves that small summary with UpNextStore
// (Shared/UpNextSnapshot.swift). Then it asks WidgetKit to redraw. Dates are saved as
// dates, so the widget can switch from "Pay tomorrow" to "Pay today" at midnight by
// itself, without the app running.

import Foundation
import WidgetKit

@MainActor
enum UpNextSync {
    /// Runs until the calling task is cancelled (sign out, or the app closes).
    static func run(uid: String, store: DataStore) async {
        let state = State(uid: uid)
        current = state
        defer { if current === state { current = nil } }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                do {
                    for try await items in store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                        whereArray: "memberIds", contains: uid) {
                        state.jamiyas = items
                        state.publish()
                        JamiyaReminders.jamiyasChanged(items, store: store)
                    }
                } catch {}
            }
            // Lammah or Qattah failing (or not set up yet) only leaves its line out.
            group.addTask { @MainActor in
                do {
                    for try await items in store.listen(Lammah.self, in: FirestorePath.lammahs,
                                                        whereArray: "participantIds", contains: uid) {
                        state.lammahs = items
                        state.publish()
                    }
                } catch {}
            }
            group.addTask { @MainActor in
                do {
                    for try await items in store.listen(Qattah.self, in: FirestorePath.qattahs,
                                                        whereArray: "participantIds", contains: uid) {
                        state.qattahs = items.filter { !$0.hasLeft(uid) }
                        state.publish()
                    }
                } catch {}
            }
        }
    }

    /// The signed-in person's lists, while `run` is going.
    private static var current: State?

    /// The app came back on screen: a Live Activity can only start then, and the day may
    /// have changed since the last update.
    static func appBecameActive() {
        current?.syncLiveActivity()
        JamiyaReminders.refresh() // notifications may have been allowed or turned off in Settings
    }

    /// The latest lists from Firestore, and what was saved last.
    @MainActor
    private final class State {
        let uid: String
        var jamiyas: [Jamiya]?
        var lammahs: [Lammah]?
        var qattahs: [Qattah]?
        var last: UpNextSnapshot? = UpNextStore.load()

        init(uid: String) { self.uid = uid }

        func syncLiveActivity() {
            guard let jamiyas else { return }
            LiveActivitySync.sync(jamiyas: jamiyas, lammahs: lammahs, me: uid)
        }

        func publish() {
            syncLiveActivity()
            // Wait until Jam'iya has answered once; the other two may not be built yet.
            guard let jamiyas else { return }
            let snapshot = UpNextBuilder.snapshot(jamiyas: jamiyas, lammahs: lammahs ?? [],
                                                  qattahs: qattahs ?? [], me: uid)
            guard snapshot != last else { return }
            last = snapshot
            UpNextStore.save(snapshot)
            WidgetCenter.shared.reloadTimelines(ofKind: UpNextStore.widgetKind)
        }
    }

    /// Signed out: the widget goes back to "Open Benah".
    static func clear() {
        JamiyaReminders.signedOut()
        LiveActivitySync.endAll()
        guard UpNextStore.load() != nil else { return }
        UpNextStore.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: UpNextStore.widgetKind)
    }
}

/// Picks the next step in each module. Pure data, so it's easy to test.
enum UpNextBuilder {
    static func snapshot(jamiyas: [Jamiya], lammahs: [Lammah], qattahs: [Qattah],
                                     me uid: String, now: Date = .now) -> UpNextSnapshot {
        // Newest first, so with two invitations (no dates to compare) the widget shows the
        // one that just arrived, not an older one.
        let jamiyas = jamiyas.sorted { $0.createdAt > $1.createdAt }
        let candidates = [
            jamiyas.compactMap { item(for: $0, me: uid, now: now) },
            lammahs.compactMap { item(for: $0, me: uid, now: now) },
            qattahs.compactMap { item(for: $0, me: uid) },
        ]
        // The most urgent per module, then the modules themselves by urgency.
        let items = candidates
            .compactMap { $0.sorted(by: UpNextItem.moreUrgent).first }
            .sorted(by: UpNextItem.moreUrgent)
        return UpNextSnapshot(items: items, week: week(jamiyas: jamiyas, lammahs: lammahs, qattahs: qattahs,
                                                       me: uid, now: now))
    }

    /// Everything for the large widget: late payments, then what's coming up by date, then
    /// things to do that have no date (votes and Qattah shares). Never an amount.
    static func week(jamiyas: [Jamiya], lammahs: [Lammah], qattahs: [Qattah],
                     me uid: String, now: Date = .now) -> [UpNextItem] {
        let all = jamiyas.compactMap { item(for: $0, me: uid, now: now) }
            + lammahs.compactMap { item(for: $0, me: uid, now: now) }
            + qattahs.compactMap { item(for: $0, me: uid) }
        let saved = all.filter { item in
            guard let date = item.date else { return item.step.needsAction }
            return BenahTime.days(from: now, to: date) < 10
        }
        .map { item in
            var item = item
            item.amountFils = nil
            return item
        }
        return Array(saved.sorted(by: UpNextItem.sooner).prefix(30))
    }

    static func item(for jamiya: Jamiya, me uid: String, now: Date) -> UpNextItem? {
        let id = "jamiya-\(jamiya.id)"
        let round = "round \(jamiya.currentRound) of \(jamiya.memberCount)"
        let joined = jamiya.memberIds.count - jamiya.invited.count
        let progress = jamiya.roundProgress
        let paid = UpNextItem.Progress(done: progress.done, total: progress.total)
        switch jamiya.listGroup(for: uid) {
        case .invitation:
            return UpNextItem(id: id, module: .jamiya, step: .jamiyaInvitation,
                              title: jamiya.name, detail: "new invitation")
        case .waiting:
            return UpNextItem(id: id, module: .jamiya, step: .jamiyaStarts, title: jamiya.name,
                              detail: "\(joined) of \(jamiya.memberCount) joined", date: jamiya.startDate,
                              progress: .init(done: joined, total: jamiya.memberCount))
        case .completed:
            return nil
        case .active:
            if jamiya.hasNotStartedYet(now: now) {
                return UpNextItem(id: id, module: .jamiya, step: .jamiyaStarts, title: jamiya.name,
                                  detail: "\(jamiya.memberCount) members", date: jamiya.firstPayoutDate)
            }
            if jamiya.needsToPay(uid, now: now) {
                return UpNextItem(id: id, module: .jamiya, step: .payJamiya, title: jamiya.name,
                                  detail: round, date: jamiya.dueDayStart(ofRound: jamiya.currentRound),
                                  progress: paid)
            }
            guard jamiya.currentRound < jamiya.memberCount else { return nil }
            return UpNextItem(id: id, module: .jamiya, step: .jamiyaNextPayment, title: jamiya.name,
                              detail: jamiya.isReceiving(uid) ? "\(round), your turn" : "\(round) \(jamiya.hasPaid(uid) ? "paid" : "sent")", date: jamiya.date(ofRound: jamiya.currentRound + 1),
                              progress: paid)
        }
    }

    static func item(for lammah: Lammah, me uid: String, now: Date) -> UpNextItem? {
        let id = "lammah-\(lammah.id)"
        switch lammah.stage {
        case .collectingAvailability where !lammah.hasSharedAvailability(uid):
            return UpNextItem(id: id, module: .lammah, step: .lammahAvailability,
                              title: lammah.title, detail: "pick your free days",
                              progress: answered(lammah, lammah.availability.keys))
        case .dateVote where lammah.votesOnDate(uid) && !lammah.hasVotedOnDate(uid) && !lammah.skipped.contains(uid):
            return UpNextItem(id: id, module: .lammah, step: .lammahDateVote,
                              title: lammah.title, detail: "vote on a date",
                              progress: answered(lammah, lammah.participantIds.filter { lammah.hasVotedOnDate($0) },
                                                 of: lammah.dateVoterIds))
        case .venueVote where !lammah.hasVotedOnVenue(uid) && !lammah.skipped.contains(uid):
            return UpNextItem(id: id, module: .lammah, step: .lammahVenueVote,
                              title: lammah.title, detail: "vote on a place",
                              progress: answered(lammah, lammah.participantIds.filter { lammah.hasVotedOnVenue($0) }))
        case .confirmed:
            guard let date = lammah.confirmedDate, date >= BenahTime.startOfDay(now) else { return nil }
            let detail = lammah.confirmedVenue?.name ?? "\(lammah.participantIds.count) going"
            // The date alone is midnight; the start time comes from the chosen parts of the day.
            let start = lammah.confirmedParts.flatMap { $0.isTimeSet ? $0.min() : nil }.map {
                BenahTime.startOfDay(date).addingTimeInterval(Double($0.startHour) * 3600)
            }
            return UpNextItem(id: id, module: .lammah, step: .lammahOuting,
                              title: lammah.title, detail: detail, date: start ?? date)
        default:
            return nil
        }
    }

    /// How many of the people who can answer have answered.
    private static func answered<Keys: Collection>(_ lammah: Lammah, _ userIds: Keys,
                                                   of voters: [String]? = nil) -> UpNextItem.Progress
    where Keys.Element == String {
        let members = voters ?? lammah.votingMemberIds
        return .init(done: members.filter { userIds.contains($0) }.count, total: members.count)
    }

    static func item(for qattah: Qattah, me uid: String) -> UpNextItem? {
        let id = "qattah-\(qattah.id)"
        switch qattah.status {
        case .voting where qattah.votes[uid] == nil:
            return UpNextItem(id: id, module: .qattah, step: .qattahVote,
                              title: qattah.title, detail: "vote on the money",
                              progress: .init(done: qattah.participantIds.filter { qattah.votes[$0] != nil }.count,
                                              total: qattah.participantIds.count))
        // A receipt: I haven't chosen what I had (the amount isn't known until I do).
        case .open where qattah.isPicking && !qattah.isSettled && uid != qattah.hostId && qattah.shares[uid] == nil:
            return UpNextItem(id: id, module: .qattah, step: .qattahShare,
                              title: qattah.title, detail: "choose your items",
                              progress: .init(done: qattah.participantIds.filter { qattah.shares[$0] != nil }.count,
                                              total: qattah.participantIds.count))
        case .open:
            // A payment I recorded that the host hasn't answered yet: nothing more for me to do.
            guard let share = qattah.shares[uid], !qattah.hasPaid(uid), qattah.waitingPayment(of: uid) == nil else { return nil }
            let left = share - (qattah.paid[uid] ?? .zero)
            guard left > .zero else { return nil }
            return UpNextItem(id: id, module: .qattah, step: .qattahShare,
                              title: qattah.title, detail: "your share", amountFils: left.fils,
                              progress: .init(done: qattah.shares.keys.filter(qattah.hasPaid).count,
                                              total: qattah.shares.count))
        default:
            return nil
        }
    }
}
