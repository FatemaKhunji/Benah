// JamiyaReminders.swift
// Phone notifications about my own Jam'iya payments. They show even when Benah is closed.
//
// 📘 Learning note
// A *local* notification is given to iOS in advance, with the time to show it. No server is
// needed, but the phone only knows what it knew the last time Benah was open. So every time
// my Jam'iyas change (I paid, the date moved, I left…), the list is worked out again
// (JamiyaReminderPlan) and iOS's list is made to match it.
// The iOS permission is asked for elsewhere (PermissionsView), never from here.

import Foundation
import UserNotifications

/// One notification to show later.
struct JamiyaReminder: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case dayBefore, dueToday, late
        /// Once a week while I still owe someone.
        case debt(week: Int, creditorId: String)
    }
    let kind: Kind
    let jamiyaId: String
    let jamiyaName: String
    let round: Int
    let date: Date
    /// The round's payment day.
    let dueDay: Date

    var id: String {
        let name = switch kind {
        case .dayBefore: "before"
        case .dueToday: "today"
        case .late: "late"
        case .debt(let week, _): "debt-\(week)"
        }
        return "jamiya-\(jamiyaId)-round-\(round)-\(name)"
    }
    static func isReminder(_ id: String) -> Bool { id.hasPrefix("jamiya-") && id.contains("-round-") }

    var creditorId: String? { if case .debt(_, let id) = kind { id } else { nil } }

    /// Never an amount: it shows on the Lock Screen. `creditor`: the first name, if known.
    func text(creditor: String?) -> (title: String, body: String) {
        let due = "Round \(round) is due \(dueDay.benahShortDay)."
        switch kind {
        case .dayBefore: return ("\(jamiyaName): payment due tomorrow", due)
        case .dueToday: return ("\(jamiyaName): payment due today", due)
        case .late:
            return ("Your payment is late",
                    "\(Jamiya.graceDays) days left before it becomes a debt · \(jamiyaName), round \(round)")
        case .debt: return ("Reminder: you still owe \(creditor ?? "money")", "\(jamiyaName), round \(round)")
        }
    }
}

/// Which reminders my phone should have waiting. Pure, so it can be tested.
enum JamiyaReminderPlan {
    /// iOS keeps 64 at most for the whole app; the soonest ones matter most.
    static let limit = 40
    static let debtWeeks = 8

    static func reminders(for jamiyas: [Jamiya], user: AppUser, now: Date = .now) -> [JamiyaReminder] {
        guard user.wantsNotifications(about: .jamiyaReminders), user.wantsNotifications(about: .jamiyaUpdates) else { return [] }
        let all = jamiyas
            .filter { $0.joinedIds.contains(user.id) && !user.hasMuted($0.id) }
            .flatMap { payments($0, me: user.id, now: now) + debts($0, me: user.id, now: now) }
            .filter { $0.date > now }
        return Array(all.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }

    /// 6 pm the day before, 9 am on the day, and 9 am the day after (late), for this round and the next ones.
    private static func payments(_ jamiya: Jamiya, me: String, now: Date) -> [JamiyaReminder] {
        let first: Int
        switch jamiya.status {
        case .active: first = max(jamiya.currentRound, 1)
        // Full and with a date: it starts by itself, and round 1 is due that same day.
        case .waiting where jamiya.everyoneJoined && jamiya.startDate != nil && jamiya.turns[me] != nil
            && !jamiya.needsNewStartDate(now: now): first = 1
        default: return []
        }
        guard first <= jamiya.memberCount else { return [] }
        return (first...jamiya.memberCount).filter { jamiya.recipient(ofRound: $0) != me }.flatMap { (round: Int) -> [JamiyaReminder] in
            let day = jamiya.dueDayStart(ofRound: round)
            let dates: [(JamiyaReminder.Kind, Date)] = [
                (.dayBefore, day.addingTimeInterval(-6 * 3600)),
                (.dueToday, day.addingTimeInterval(9 * 3600)),
                (.late, day.addingTimeInterval(33 * 3600)),
            ]
            return dates.compactMap { (kind, date) -> JamiyaReminder? in
                // This round: only while I still have to pay (paid, sent, covered and cancelled out don't count).
                if jamiya.status == .active, round == jamiya.currentRound, !jamiya.needsToPay(me, now: date) { return nil }
                return JamiyaReminder(kind: kind, jamiyaId: jamiya.id, jamiyaName: jamiya.name, round: round, date: date, dueDay: day)
            }
        }
    }

    /// 10 am on the first day of each coming week (the same 7-day weeks as the in-app reminders),
    /// except the week whose reminder was already sent.
    private static func debts(_ jamiya: Jamiya, me: String, now: Date) -> [JamiyaReminder] {
        guard jamiya.status != .waiting else { return [] }
        let thisWeek = JamiyaService.week(now: now)
        return (thisWeek...thisWeek + debtWeeks).filter { $0 != jamiya.debtNoticeWeek }.flatMap { (week: Int) -> [JamiyaReminder] in
            // A week starts at 3 am Bahrain time.
            let date = Date(timeIntervalSince1970: Double(week) * 7 * 24 * 3600 + 7 * 3600)
            return jamiya.ledger(now: date).debts(of: me).filter(\.needsPayment).map { share in
                JamiyaReminder(kind: .debt(week: week, creditorId: share.creditorId), jamiyaId: jamiya.id, jamiyaName: jamiya.name,
                               round: share.round, date: date, dueDay: jamiya.dueDayStart(ofRound: share.round))
            }
        }
    }
}

@MainActor
enum JamiyaReminders {
    private static var user: AppUser?
    private static var jamiyas: [Jamiya]?
    private static var store: DataStore?
    private static var task: Task<Void, Never>?

    /// My profile loaded or changed (muted a Jam'iya, turned Jam'iya or payment reminders off).
    static func userChanged(_ newUser: AppUser?) {
        // Nil also while the profile is loading: only signing out clears the reminders.
        guard let newUser else { return }
        user = newUser
        refresh()
    }

    /// My Jam'iyas changed: a payment, a date, a round, joining or leaving.
    static func jamiyasChanged(_ newJamiyas: [Jamiya], store newStore: DataStore) {
        jamiyas = newJamiyas
        store = newStore
        changedMeanwhile = isCatchingUp
        refresh()
    }

    /// Makes iOS's list match the plan. One at a time: a newer call replaces an older one.
    static func refresh() {
        guard let user, let jamiyas else { return }
        catchUp()
        let store = store
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let wanted = await NotificationPermission.isAllowed() ? JamiyaReminderPlan.reminders(for: jamiyas, user: user) : []
            if let store { await MemberNames.shared.load(Array(Set(wanted.compactMap(\.creditorId))), from: store) }
            for jamiya in jamiyas where jamiya.isHost(user.id) { await scheduleStartCheck(for: jamiya) }
            let requests = wanted.map(request)
            let pending = await center.pendingNotificationRequests().filter { JamiyaReminder.isReminder($0.identifier) }
            guard !Task.isCancelled else { return }
            let keep = Set(requests.map(\.identifier))
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !keep.contains($0) })
            for request in requests where !pending.contains(where: { isSame($0, request) }) {
                guard !Task.isCancelled else { return }
                try? await center.add(request) // the same id replaces the old one
            }
        }
    }

    // MARK: Moving on by date

    private static var isCatchingUp = false
    /// My Jam'iyas changed during a catch-up: look once more after it.
    private static var changedMeanwhile = false
    private static var isWaitingForConnection = false
    private static var newDay: Task<Void, Never>?

    /// The Jam'iyas of mine that are due for something: the next round, finishing, or a notice.
    /// Not my invitations. Pure, so it can be tested.
    nonisolated static func due(_ jamiyas: [Jamiya], me: String, now: Date = .now) -> [Jamiya] {
        jamiyas.filter { $0.joinedIds.contains(me) && ($0.isDueToMoveOn(now: now) || $0.hasNoticesToSend(now: now)) }
    }

    /// Starts due rounds, finishes finished Jam'iyas and sends the late and debt notices, without
    /// anyone opening the Jam'iya: when my Jam'iyas load or change, when the app comes back on
    /// screen, when a new day starts and when the connection is back. Each step is claimed in a
    /// transaction, so only one phone does it, and nothing is saved for a Jam'iya that isn't due.
    private static func catchUp() {
        waitForNewDay()
        guard !isCatchingUp, let me = user, let store, let mine = jamiyas else { return }
        let due = due(mine, me: me.id)
        guard !due.isEmpty else { return }
        guard Connectivity.shared.isOnline else { return waitForConnection() }
        isCatchingUp = true
        Task {
            let service = JamiyaService(store: store, me: me)
            for jamiya in due where user?.id == me.id {
                await service.moveOnIfDue(jamiya)
                await service.sendAutomaticNotices(jamiya.id)
            }
            isCatchingUp = false
            if changedMeanwhile {
                changedMeanwhile = false
                catchUp()
            }
        }
    }

    /// At midnight in Bahrain, while the app stays open.
    private static func waitForNewDay() {
        newDay?.cancel()
        let midnight = BenahTime.today.addingTimeInterval(24 * 3600)
        newDay = Task {
            try? await Task.sleep(for: .seconds(midnight.timeIntervalSinceNow + 2))
            if !Task.isCancelled { refresh() }
        }
    }

    private static func waitForConnection() {
        guard !isWaitingForConnection else { return }
        isWaitingForConnection = true
        withObservationTracking { _ = Connectivity.shared.isOnline } onChange: {
            Task { @MainActor in
                isWaitingForConnection = false
                refresh()
            }
        }
    }

    /// Signed out: nothing about this account may show on this phone.
    static func signedOut() {
        user = nil
        jamiyas = nil
        newDay?.cancel()
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        }
    }

    private static func isSame(_ a: UNNotificationRequest, _ b: UNNotificationRequest) -> Bool {
        a.identifier == b.identifier && a.content.title == b.content.title && a.content.body == b.content.body
            && (a.trigger as? UNCalendarNotificationTrigger)?.dateComponents == (b.trigger as? UNCalendarNotificationTrigger)?.dateComponents
    }

    private static func request(_ reminder: JamiyaReminder) -> UNNotificationRequest {
        let creditor = reminder.creditorId.flatMap { MemberNames.shared.names[$0] }?.split(separator: " ").first.map(String.init)
        let text = reminder.text(creditor: creditor)
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.threadIdentifier = reminder.jamiyaId
        content.userInfo = ["groupId": reminder.jamiyaId, "module": Module.jamiya.rawValue,
                            "referenceId": reminder.creditorId == nil ? "" : JamiyaService.moneyOwedReference]
        // An exact moment in Bahrain, also when the phone is in another time zone.
        var moment = BenahTime.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        moment.timeZone = BenahTime.calendar.timeZone
        return UNNotificationRequest(identifier: reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false))
    }

    /// Host only: 9 am (Bahrain) on the start day, if places are still open then, tells the
    /// host it can't start and opens the Jam'iya (to pick a new date). Rescheduled whenever
    /// the date or the members change; removed once everyone has joined, and while the host has
    /// muted this Jam'iya or turned Jam'iya notifications off.
    static func scheduleStartCheck(for jamiya: Jamiya) async {
        let center = UNUserNotificationCenter.current()
        let id = "jamiya-\(jamiya.id)-start-check"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard jamiya.status == .waiting, !jamiya.everyoneJoined, let start = jamiya.startDate else { return }
        let fireDate = BenahTime.startOfDay(start).addingTimeInterval(33 * 3600) // 9 am the day after
        guard fireDate > .now, await NotificationPermission.isAllowed() else { return }
        if let user, user.hasMuted(jamiya.id) || !user.wantsNotifications(about: .jamiyaUpdates) { return }

        let content = UNMutableNotificationContent()
        content.title = "\(jamiya.name) didn't start"
        content.body = "Not everyone joined in time. Tap to pick a new start date."
        content.sound = .default
        content.userInfo = ["groupId": jamiya.id, "module": Module.jamiya.rawValue]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireDate.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
