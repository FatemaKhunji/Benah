// LammahReminders.swift
// The host's reminders, in the same two places as in a Jam'iya:
//   the ⋯ menu            Remind everyone waiting   (LammahDetailView)
//   a person's row        slide left: Remind        (LammahMemberActionsRow)
// Sent straight away, to each person once an hour at most for the same step.

import SwiftUI

/// A person's row in a Lammah. The host slides it left to remind someone who hasn't answered
/// yet, and for whatever else the page offers (Remove).
struct LammahMemberActionsRow<Content: View>: View {
    let lammah: Lammah
    let userId: String
    /// The one open row of the page.
    @Binding var openId: String?
    /// The page's own actions, after Remind.
    var more: [SwipeButton] = []
    @ViewBuilder let content: Content

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SwipeButtonsRow(id: userId, actions: actions, openId: $openId) { content }
    }

    private var actions: [SwipeButton] {
        let myId = session.currentUser?.id
        guard lammah.isHost(myId), lammah.remindableIds.contains(userId) else { return more }
        let first = MemberNames.shared.firstName(userId)
        let isReady = LammahReminders.canRemind(userId, in: lammah, by: myId)
        return [SwipeButton(.remind, title: isReady ? nil : "Reminded", symbol: isReady ? nil : "checkmark",
                            spoken: isReady ? "Remind \(first)" : "\(first) was reminded less than an hour ago",
                            isOn: isReady) {
            Task {
                await LammahReminders.send(to: [userId], in: lammah, session: session,
                                           toasts: toasts, reduceMotion: reduceMotion)
            }
        }] + more
    }
}

@MainActor
enum LammahReminders {
    /// Not reminded about this step in the last hour.
    static func canRemind(_ userId: String, in lammah: Lammah, by myId: String?) -> Bool {
        guard let key = lammah.reminderKey else { return false }
        return JamiyaRemindLimit.shared.next(userId, in: key, by: myId) == nil
    }

    /// Everyone a reminder would go to now.
    static func ready(in lammah: Lammah, by myId: String?) -> [String] {
        lammah.remindableIds.filter { canRemind($0, in: lammah, by: myId) }
    }

    /// Sends it and says who got it, or why nobody did.
    static func send(to userIds: [String], in lammah: Lammah, session: AppSession,
                     toasts: ToastCenter, reduceMotion: Bool) async {
        guard let me = session.currentUser else { return }
        do {
            let result = try await LammahService(store: session.store, me: me).remind(userIds, in: lammah.id)
            if let problem = JamiyaRemindLimit.problem(result) {
                toasts.show(problem, tone: result.tooSoon ? .info : .danger, reduceMotion: reduceMotion)
            } else {
                toasts.show("Reminder sent to \(MemberNames.shared.list(result.reminded))", tone: .success,
                            reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
