// MemberActionsRow.swift
// Task: J7 · Active round & reminders
//
// What sliding a member's row left offers, on the Jam'iya's page and on a round that is over:
//   Remind     the host, and whoever is owed. Sent straight away.
//   Paid cash  only whoever is owed. Marked as paid, with Undo for a few seconds (JamiyaCash).
//   Cover      anyone else, once it's late. Dimmed until I've recorded my own payment. Asks first.
// The buttons themselves are the app's own: see SwipeButtonsRow and RowAction.

import SwiftUI

struct MemberActionsRow<Content: View>: View {
    let jamiya: Jamiya
    let share: JamiyaShare
    let myId: String?
    /// The one open row of the page.
    @Binding var openId: String?
    /// The page asks first (see `asksToCover`).
    let cover: () -> Void
    @ViewBuilder let content: Content

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false

    private var names: MemberNames { MemberNames.shared }
    private var first: String { names.firstName(share.memberId) }

    var body: some View {
        SwipeButtonsRow(id: share.id, actions: actions, openId: $openId) { content }
    }

    private var actions: [SwipeButton] {
        var list: [SwipeButton] = []
        if jamiya.canRemind(share, by: myId) {
            let isReady = JamiyaRemindLimit.shared.next(share.memberId, in: jamiya.id, by: myId) == nil
            list.append(SwipeButton(.remind, title: isReady ? nil : "Reminded", symbol: isReady ? nil : "checkmark",
                                    spoken: isReady ? "Remind \(first)" : "\(first) was reminded less than an hour ago",
                                    isOn: isReady && !busy) { Task { await remind() } })
        }
        if jamiya.canReceiveCash(share, by: myId) {
            list.append(SwipeButton(.paidCash, spoken: "Mark \(first) as paid in cash", run: markPaid))
        }
        if jamiya.canCover(share, by: myId) {
            let mustPayFirst = jamiya.needsToPay(myId ?? "")
            list.append(SwipeButton(.cover, spoken: "Cover \(first)'s payment", blocked: mustPayFirst ? "Pay your own share first" : nil) {
                if mustPayFirst {
                    toasts.show("\(JamiyaError.payOwnFirst.localizedDescription).", tone: .info, reduceMotion: reduceMotion)
                } else {
                    cover()
                }
            })
        }
        return list
    }

    private func remind() async {
        guard let me = session.currentUser, !busy else { return }
        busy = true
        defer { busy = false }
        let result = await JamiyaService(store: session.store, me: me).remindToPay([share], in: jamiya)
        if let problem = JamiyaRemindLimit.problem(result) {
            toasts.show(problem, tone: result.tooSoon ? .info : .danger, reduceMotion: reduceMotion)
        } else {
            toasts.show("Reminder sent to \(names.list(result.reminded))", tone: .success, reduceMotion: reduceMotion)
        }
    }

    private func markPaid() {
        JamiyaCash.shared.markPaid(share, in: jamiya, session: session, toasts: toasts, reduceMotion: reduceMotion)
    }
}

extension JamiyaCash {
    /// Paid cash, from a member's row or a debt: looks paid at once, with Undo in the banner.
    func markPaid(_ share: JamiyaShare, in jamiya: Jamiya, session: AppSession, toasts: ToastCenter, reduceMotion: Bool) {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me), jamiyaId = jamiya.id
        let id = mark(share, in: jamiyaId, by: me.id) {
            do {
                try await service.receiveCash(share, in: jamiyaId)
                return true
            } catch {
                toasts.show(JamiyaPaymentProblem.text(for: error, couldNot: "save this"), tone: .danger, reduceMotion: reduceMotion)
                return false
            }
        }
        toasts.show("\(MemberNames.shared.name(share.memberId)) marked as paid", tone: .success, reduceMotion: reduceMotion) {
            if self.undo(id) {
                toasts.show("Undone", tone: .info, reduceMotion: reduceMotion)
            } else {
                toasts.show("It's already saved, so it can't be undone.", tone: .info, reduceMotion: reduceMotion)
            }
        }
    }
}

extension View {
    /// "Cover Sara's payment?" Then `then` opens the page to say how I paid.
    func asksToCover(_ share: Binding<JamiyaShare?>, in jamiya: Jamiya, then: @escaping (JamiyaShare) -> Void) -> some View {
        let pair = share.wrappedValue.map { MemberNames.shared.pair($0.memberId, $0.receiverId) }
        return alert("Cover \(pair.map { "\($0.0)'s" } ?? "this") payment?",
                     isPresented: Binding(get: { share.wrappedValue != nil }, set: { if !$0 { share.wrappedValue = nil } }),
                     presenting: share.wrappedValue) { item in
            Button("Continue") { then(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            let (member, receiver) = MemberNames.shared.pair(item.memberId, item.receiverId)
            Text("You pay \(receiver) \(jamiya.monthlyContribution.formatted()) for them. Once \(receiver) confirms it, \(member) owes you instead.")
        }
    }
}

extension Jamiya {
    /// The host, or whoever is owed, for a member who still has to pay. Someone who isn't the host reminds
    /// only once the server keeps the times they share with the host.
    @MainActor func canRemind(_ share: JamiyaShare, by userId: String?) -> Bool {
        guard let userId, status == .active, share.memberId != userId, share.needsPayment, share.coveredBy == nil else { return false }
        return isHost(userId) || share.creditorId == userId && JamiyaRemindLimit.shared.isShared(id)
    }
}
