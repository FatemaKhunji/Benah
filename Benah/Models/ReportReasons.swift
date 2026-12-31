// ReportReasons.swift
// Task X2 (Sarah Aljannusani, with Ghufran's "Report a problem", G2): the kinds of report a
// member can send, and which of them are about money.

import Foundation

enum ReportReason {
    // Money (Jam'iya and Qattah)
    static let paidNotConfirmed = "I paid but it isn't confirmed"
    /// The receiver answered "I didn't receive it", but the payer did pay (31 Dec, Sarah).
    static let saidNotReceived = "I paid, but they said they didn't receive it"
    /// The receiver confirmed it, or tapped Paid cash, by accident, and Undo is over (31 Dec, Sarah).
    static let markedByMistake = "I marked it as paid by mistake"
    static let notPaying = "Someone isn't paying"
    static let wrongAmount = "Wrong amount or share"
    static let fakeProof = "Scam or fake proof"
    // About the group itself
    static let fakeGroup = "Fake or scam group"
    /// Lammah: a stranger or a fake name. The admin can remove them (31 Dec, Sarah).
    static let stranger = "Someone who shouldn't be here"
    // Everything else
    /// No longer offered (30 Dec, Sarah): Benah has no chat, so an admin can't check it.
    /// Kept so older reports still show and sort correctly.
    static let behaviour = "A member is behaving badly"
    static let wrongInfo = "Wrong information in the group"
    static let other = "Something else"

    /// A restricted member asks for their restriction to be looked at again (Appeal).
    static let appeal = "Please review my restriction"

    /// Before the money reasons were split up (older reports).
    static let legacyPayment = "A payment problem"

    static let payment = [paidNotConfirmed, notPaying, wrongAmount, fakeProof]
    static let general = [wrongInfo, other]

    /// What "Report a problem" offers: a Lammah has no money in it.
    static func choices(for module: Module?) -> [String] {
        module == .lammah ? general : payment + general
    }

    /// Reports that are about one member: "Report a problem" asks who.
    static func isAboutPerson(_ reason: String) -> Bool {
        [paidNotConfirmed, saidNotReceived, notPaying, fakeProof, stranger, behaviour].contains(reason)
    }

    /// Reports that can't be sent without choosing the member.
    static func needsPerson(_ reason: String) -> Bool {
        [notPaying, stranger, behaviour].contains(reason)
    }

    /// Only the host can fix these, so "Remind the host" is offered (29 Dec, Sarah): the amount
    /// or share, or the group's details. A payment that wasn't confirmed is the receiver's to
    /// answer, and a scam or someone not paying is the admin's to decide.
    static func hostCanCheck(_ reason: String) -> Bool { reason == wrongAmount || reason == wrongInfo }

    /// Report a problem asks first: the group itself, or a person in it (28 Dec, Sarah).
    /// `hasMoney`: a running Jam'iya, or a Qattah (it collects from the start). Never a
    /// Lammah, never a Jam'iya still waiting for members: then nothing mentions payments.
    static func groupReasons(hasMoney: Bool) -> [String] {
        hasMoney ? [fakeGroup, wrongAmount, wrongInfo, other] : [fakeGroup, wrongInfo, other]
    }
    /// Only what an admin can check in Benah (30 Dec, Sarah): the payments, or the member
    /// explains in "Something else".
    /// A member can also say "I paid but it isn't confirmed" about the person they paid
    /// (31 Dec, Sarah); the host is the one who receives, so they don't get it.
    /// A Lammah's host can remove people themselves, so only the members get `stranger`.
    static func personReasons(hasMoney: Bool, byHost: Bool = false, module: Module? = nil) -> [String] {
        if module == .lammah { return byHost ? [other] : [stranger, other] }
        guard hasMoney else { return [other] }
        return byHost ? [fakeProof, notPaying, other] : [paidNotConfirmed, fakeProof, notPaying, other]
    }

    static func isPayment(_ reason: String) -> Bool {
        payment.contains(reason) || [saidNotReceived, markedByMistake, legacyPayment].contains(reason)
    }

    /// From a Jam'iya payment's details: only what can be wrong with it now, for this person (31 Dec).
    /// The first one is what they most likely came for.
    static func forPayment(_ payment: JamiyaPayment, by userId: String?) -> [String] {
        switch payment.status {
        case .sent: [paidNotConfirmed, other]
        case .rejected: payment.payerId == userId ? [saidNotReceived, other] : [fakeProof, other]
        case .confirmed: [markedByMistake, other]
        }
    }
    /// The same from a Qattah payment, where the host is the one who receives (31 Dec).
    static func forQattahPayment(_ status: QattahPayment.Status, byHost: Bool) -> [String] {
        switch status {
        case .sent: byHost ? [fakeProof, other] : [paidNotConfirmed, other]
        case .rejected: byHost ? [fakeProof, other] : [saidNotReceived, other]
        case .confirmed: byHost ? [markedByMistake, other] : [other]
        }
    }
    static func person(inQattahPaymentBy payerId: String, host: String?, for reason: String) -> String? {
        switch reason {
        case paidNotConfirmed, saidNotReceived: host
        case fakeProof: payerId
        default: nil
        }
    }
    /// Who such a report is about: the receiver, or the payer when the proof looks fake.
    static func person(in payment: JamiyaPayment, for reason: String) -> String? {
        switch reason {
        case paidNotConfirmed, saidNotReceived: payment.receiverId
        case fakeProof: payment.payerId
        default: nil
        }
    }
}

extension ReportReason {
    /// The admin's note on a report that a payment decision closed.
    static func decision(received: Bool) -> String { received ? "Payment decided: received" : "Payment decided: not received" }
    /// With what the admin wrote, if anything.
    static func decision(received: Bool, note: String?) -> String {
        [decision(received: received), note].compactMap { $0 }.joined(separator: " · ")
    }
}

extension Report {
    /// Closed by deciding its payment, with nothing else to do.
    var paymentDecision: String? {
        guard outcome == .noAction, paymentId != nil else { return nil }
        return [true, false].map(ReportReason.decision).first { adminNote == $0 || adminNote?.hasPrefix($0 + " · ") == true }
    }
    /// The admin's own words, without the decision already shown as the title.
    var writtenNote: String? {
        guard let decision = paymentDecision else { return adminNote }
        let rest = adminNote?.dropFirst(decision.count + 3) ?? ""
        return rest.isEmpty ? nil : String(rest)
    }
    /// How it was resolved, for admins.
    var outcomeTitle: String? { paymentDecision ?? outcome?.title }
}

/// The admin's answer about a reported payment, and who made the mistake (31 Dec, Sarah): that's
/// who a warning or restriction is for, also when they reported it themselves.
struct PaymentDecision: Equatable, Sendable {
    let received: Bool
    /// It counted as paid, and the one who marked it so reported the mistake.
    var undoesPaid = false
    /// The receiver had said it didn't arrive (not only left it unanswered).
    var wasRefused = false
    let payerId: String
    let receiverId: String

    var personId: String { received || undoesPaid ? receiverId : payerId }
    /// The two people in the payment, the one who made the mistake first.
    var people: [String] { personId == payerId ? [payerId, receiverId] : [receiverId, payerId] }

    /// What they did, for the warning or the restriction. The admin can change it.
    var note: String {
        if undoesPaid { return Self.markedUnpaid }
        if !received { return Self.recordedUnpaid }
        return wasRefused ? Self.refusedPaid : Self.leftUnanswered
    }
    /// "…is for Layla, who marked it as paid".
    var why: String {
        if undoesPaid { return "who marked it as paid" }
        if !received { return "who recorded the payment" }
        return wasRefused ? "who said it didn't arrive" : "who didn't answer"
    }

    /// "Change to not paid", for the question before it's saved.
    var title: String { received ? "Mark as received" : undoesPaid ? "Change to not paid" : "Mark as not received" }

    static let markedUnpaid = "Marking a payment as paid when it wasn't"
    static let recordedUnpaid = "Recording a payment that didn't arrive"
    static let refusedPaid = "Saying a payment didn't arrive when it did"
    static let leftUnanswered = "Not confirming a payment that arrived"
    static let notes = [markedUnpaid, recordedUnpaid, refusedPaid, leftUnanswered]
}

/// My own reports about one group: what can still be sent (31 Dec, Sarah).
extension Array where Element == Report {
    /// Still open and sent from the group's menu. A payment's reports have their own limit.
    func openReports(about personId: String) -> [Report] {
        filter { $0.status == .open && $0.paymentId == nil && $0.aboutUserId == personId }
    }
    /// The same problem about the same person is already open. "Something else" can be anything,
    /// so it only counts as the same when the words are the same too.
    func hasOpenReport(about personId: String, reason: String, details: String = "") -> Bool {
        func plain(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return openReports(about: personId).contains {
            $0.reason == reason && (reason != ReportReason.other || plain($0.details) == plain(details))
        }
    }
}

/// Reports tab: whose reports.
enum ReportTab: String, CaseIterable, Identifiable, Sendable {
    /// Open and nobody has taken it yet.
    case new
    /// Open and taken by me.
    case mine
    /// Everything, open and resolved, by anyone.
    case all
    /// Resolved (or answered), by anyone.
    case done
    var id: String { rawValue }
    var title: String {
        switch self {
        case .new: "New"
        case .mine: "Mine"
        case .all: "All"
        case .done: "Done"
        }
    }
    /// The tabs the Reports screen shows: New · Mine · Done.
    static let shownTabs: [ReportTab] = [.new, .mine, .done]
}

/// Reports screen, on top: what kind of thing members sent.
enum ReportKind: String, CaseIterable, Identifiable, Sendable {
    /// Everything members sent: reports, appeals and questions together.
    case all
    /// Problems from "Report a problem" in a group.
    case reports
    /// Restricted members asking to lift their restriction.
    case appeals
    /// Profile → Q&A → Ask a question.
    case questions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .reports: "Reports"
        case .appeals: "Appeals"
        case .questions: "Questions"
        }
    }

    func matches(_ report: Report) -> Bool {
        switch self {
        case .all: true
        case .reports: !report.isAppeal && !report.isAsk
        case .appeals: report.isAppeal
        case .questions: report.isAsk
        }
    }

    /// The filter chips under Reports (appeals and questions don't need them).
    var topics: [ReportTopic] {
        self == .reports ? [.any, .jamiya, .lammah, .qattah, .payment] : []
    }
}

/// Reports tab: what they're about.
enum ReportTopic: String, CaseIterable, Identifiable, Sendable {
    case any, jamiya, lammah, qattah, payment, appeal, question
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: "All"
        case .jamiya: "Jam'iya"
        case .lammah: "Lammah"
        case .qattah: "Qattah"
        case .payment: "Payment problems"
        case .appeal: "Appeals"
        case .question: "Questions"
        }
    }

    func matches(_ report: Report) -> Bool {
        switch self {
        case .any: true
        case .jamiya: report.module == .jamiya
        case .lammah: report.module == .lammah
        case .qattah: report.module == .qattah
        case .payment: ReportReason.isPayment(report.reason)
        case .appeal: report.isAppeal
        case .question: report.isAsk
        }
    }
}

extension Report {
    /// A restricted member asking for a review (sent from "Your account is restricted").
    var isAppeal: Bool { reason == ReportReason.appeal }
    /// A member's question (Profile → Q&A → Ask a question, Ghufran's task).
    var isAsk: Bool { isQuestion == true }
    /// "question" or "report", for the wording on the admin screens.
    var noun: String { isAsk ? "question" : isAppeal ? "appeal" : "report" }
}
