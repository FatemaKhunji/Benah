// AdminReportsManageTests.swift
// Tasks X2 (Reports) and X5 (Manage), Sarah Aljannusani. Run with ⌘U, no Firebase needed.

import XCTest
@testable import Benah

final class AdminReportsManageTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func report(_ id: String, open: Bool = true, hoursAgo: Double = 0, resolvedHoursAgo: Double? = nil) -> Report {
        Report(id: id, reporterId: "r", reporterName: "Maryam", module: .jamiya, groupId: "g",
               groupName: "Family circle", aboutUserId: nil, aboutName: nil, reason: "A payment problem",
               status: open ? .open : .resolved,
               createdAt: base.addingTimeInterval(-hoursAgo * 3600),
               resolvedAt: resolvedHoursAgo.map { base.addingTimeInterval(-$0 * 3600) })
    }

    // MARK: Reports

    func testOpenAndResolvedListsNewestFirst() {
        let reports = [report("old", hoursAgo: 5), report("new", hoursAgo: 1),
                       report("doneEarly", open: false, hoursAgo: 9, resolvedHoursAgo: 8),
                       report("doneLate", open: false, hoursAgo: 9, resolvedHoursAgo: 2)]
        XCTAssertEqual(AdminReportsView.filtered(reports, .open).map(\.id), ["new", "old"])
        XCTAssertEqual(AdminReportsView.filtered(reports, .resolved).map(\.id), ["doneLate", "doneEarly"],
                       "resolved: the most recently resolved first")
    }

    func testResolvingRecordsOutcomeAndWho() {
        var r = report("1")
        let ali = AppUser(id: "ali", firstName: "Ali", surname: "Hasan", phone: "36001122")
        AdminService.resolving(&r, outcome: .warning, person: ali, note: "Late twice", at: base)
        XCTAssertEqual(r.status, .resolved)
        XCTAssertEqual(r.outcome, .warning)
        XCTAssertEqual(r.aboutUserId, "ali")
        XCTAssertEqual(r.aboutName, "Ali Hasan")
        XCTAssertEqual(r.adminNote, "Late twice")
        XCTAssertEqual(r.resolvedAt, base)
    }

    func testNoActionDoesNotNameAnyone() {
        var r = report("1")
        let ali = AppUser(id: "ali", firstName: "Ali", surname: "Hasan", phone: "36001122")
        AdminService.resolving(&r, outcome: .noAction, person: ali, note: nil, at: base)
        XCTAssertNil(r.aboutUserId)
        XCTAssertFalse(Report.Outcome.noAction.needsPerson)
        XCTAssertTrue(Report.Outcome.restrict.needsPerson)
    }

    func testWarningSaysWhereAndWhy() {
        let text = AdminService.warningText(report: report("1"), note: nil)
        XCTAssertTrue(text.contains("Family circle"))
        XCTAssertTrue(text.contains("A payment problem"), "without a note, the reason is used")
        XCTAssertTrue(AdminService.warningText(report: report("1"), note: "Didn't pay twice").contains("Didn't pay twice"))
    }

    // MARK: Manage

    func testPausingOneFeatureLeavesTheOthers() {
        var status = FeatureStatus()
        XCTAssertFalse(status.anyPaused)
        status.set(.lammah, paused: true)
        XCTAssertTrue(status.isPaused(.lammah))
        XCTAssertFalse(status.isPaused(.jamiya))
        XCTAssertFalse(status.isPaused(.qattah))
        XCTAssertTrue(status.anyPaused)
        status.set(.lammah, paused: false)
        XCTAssertFalse(status.anyPaused)
    }

    func testActionLogLine() {
        let entry = AdminAction(id: "1", kind: .removeMember, adminId: "a", adminName: "Benah Admin",
                                target: .jamiya, targetId: "g", targetName: "Family circle",
                                personId: "n", personName: "Noor Ahmed", note: "Fake name")
        XCTAssertEqual(entry.title, "Removed a member")
        XCTAssertEqual(AdminActionLogView.line(for: entry), "By Benah Admin · Noor Ahmed · Family circle · Fake name")
    }

    func testOnlyTheSuperAdminHasTheAdminsType() {
        XCTAssertEqual(LogCategory.types(superAdmin: true), LogCategory.allCases)
        XCTAssertEqual(LogCategory.types(superAdmin: false), [.people, .reports, .groups, .app])
        XCTAssertEqual(LogCategory(.deactivateAdmin), .admins)
        XCTAssertEqual(LogCategory(.reactivateAdmin), .admins)
    }

    // MARK: Take this report · New · Mine · All · topics

    func testTakeMovesAReportFromNewToMine() throws {
        var r = report("a")
        try AdminService.taking(&r, by: "sarah", name: "Sarah Aljannusani")
        XCTAssertEqual(r.handlerName, "Sarah Aljannusani")
        let all = [r, report("b", hoursAgo: 2)]
        XCTAssertEqual(AdminReportsView.shown(all, tab: .new, topic: .any, me: "sarah").map(\.id), ["b"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .mine, topic: .any, me: "sarah").map(\.id), ["a"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .mine, topic: .any, me: "fatima").map(\.id), [],
                       "Someone else's report isn't in my Mine list")
        XCTAssertEqual(AdminReportsView.shown(all, tab: .all, topic: .any, me: "fatima").count, 2)
    }

    func testCantTakeAReportSomeoneElseHas() throws {
        var r = report("a")
        try AdminService.taking(&r, by: "fatima", name: "Fatima Ahmed")
        XCTAssertThrowsError(try AdminService.taking(&r, by: "sarah", name: "Sarah Aljannusani"))
        XCTAssertEqual(r.handlerId, "fatima")
        var done = report("d", open: false)
        XCTAssertThrowsError(try AdminService.taking(&done, by: "sarah", name: "Sarah"))
    }

    /// 31 Dec, Sarah: deciding a payment closes its report, and it says what was decided.
    func testAReportClosedByAPaymentDecisionSaysTheDecision() {
        var r = Report(id: "p1_bob", reporterId: "bob", reporterName: "Bob", module: .qattah, groupId: "q", paymentId: "p1",
                       reason: ReportReason.markedByMistake)
        XCTAssertNil(r.outcomeTitle, "still open")
        AdminService.resolving(&r, outcome: .noAction, person: nil, note: ReportReason.decision(received: false), at: .now, by: "a", name: "A")
        XCTAssertEqual(r.status, .resolved)
        XCTAssertEqual(r.outcomeTitle, "Payment decided: not received")
        XCTAssertNil(r.writtenNote)
        AdminService.resolving(&r, outcome: .noAction, person: nil, note: ReportReason.decision(received: false, note: "Called both"),
                               at: .now, by: "a", name: "A")
        XCTAssertEqual(r.outcomeTitle, "Payment decided: not received")
        XCTAssertEqual(r.writtenNote, "Called both")
        AdminService.resolving(&r, outcome: .noAction, person: nil, note: "Sorted out", at: .now, by: "a", name: "A")
        XCTAssertNil(r.paymentDecision)
        XCTAssertEqual(r.outcomeTitle, Report.Outcome.noAction.title)
        AdminService.resolving(&r, outcome: .warning, person: nil, note: ReportReason.decision(received: true), at: .now, by: "a", name: "A")
        XCTAssertEqual(r.outcomeTitle, Report.Outcome.warning.title)
    }

    /// 31 Dec, Sarah: a warning or restriction after a decision is for whoever made the mistake.
    func testAPaymentDecisionNamesWhoMadeTheMistake() {
        let undone = PaymentDecision(received: false, undoesPaid: true, payerId: "ali", receiverId: "layla")
        XCTAssertEqual(undone.personId, "layla", "she marked it as paid, not Ali")
        XCTAssertEqual(undone.people, ["layla", "ali"])
        XCTAssertEqual(undone.note, PaymentDecision.markedUnpaid)
        let refused = PaymentDecision(received: false, payerId: "ali", receiverId: "layla")
        XCTAssertEqual(refused.personId, "ali")
        XCTAssertEqual(refused.note, PaymentDecision.recordedUnpaid)
        let arrived = PaymentDecision(received: true, wasRefused: true, payerId: "ali", receiverId: "layla")
        XCTAssertEqual(arrived.personId, "layla")
        XCTAssertEqual(arrived.note, PaymentDecision.refusedPaid)
        XCTAssertEqual(PaymentDecision(received: true, payerId: "ali", receiverId: "layla").note, PaymentDecision.leftUnanswered)
    }

    func testAWarningToTheReporterDoesNotSayTheyWereReported() {
        let r = Report(id: "p1_layla", reporterId: "layla", reporterName: "Layla", module: .jamiya, groupId: "j", groupName: "Family circle",
                       paymentId: "p1", reason: ReportReason.markedByMistake)
        let own = AdminService.warningText(report: r, note: PaymentDecision.markedUnpaid, to: "layla")
        XCTAssertTrue(own.hasPrefix("We looked at the report you sent in Family circle: marking a payment as paid when it wasn't. Please"), own)
        XCTAssertTrue(AdminService.warningText(report: r, note: nil, to: "layla").hasPrefix("We looked at the report you sent in Family circle. Please"))
        XCTAssertTrue(AdminService.warningText(report: r, note: "Late", to: "ali").hasPrefix("We received a report about you in Family circle: Late."))
    }

    /// Only whoever got the money, on a payment that counts as paid.
    func testMarkedByMistakeIsOnlyForAPaidPaymentsReceiver() {
        let mistake = ReportReason.markedByMistake
        for hasMoney in [true, false] {
            XCTAssertFalse(ReportReason.groupReasons(hasMoney: hasMoney).contains(mistake))
            for byHost in [true, false] { XCTAssertFalse(ReportReason.personReasons(hasMoney: hasMoney, byHost: byHost).contains(mistake)) }
        }
        for status in [QattahPayment.Status.sent, .rejected] {
            XCTAssertFalse(ReportReason.forQattahPayment(status, byHost: true).contains(mistake))
        }
        XCTAssertTrue(ReportReason.forQattahPayment(.confirmed, byHost: true).contains(mistake))
        XCTAssertFalse(ReportReason.forQattahPayment(.confirmed, byHost: false).contains(mistake))
    }

    func testResolvingSavesWhoResolvedIt() {
        var r = report("a")
        AdminService.resolving(&r, outcome: .noAction, person: nil, note: nil, at: base, by: "sarah", name: "Sarah A")
        XCTAssertEqual(r.resolvedByName, "Sarah A")
        XCTAssertEqual(r.handlerId, "sarah", "Resolved without taking it first: the resolver handled it")
    }

    func testTopicsAndPaymentReasons() {
        var lammah = report("l"); lammah.module = .lammah; lammah.reason = ReportReason.behaviour
        var proof = report("p"); proof.reason = ReportReason.fakeProof
        let old = report("o")   // "A payment problem", from before the reasons were split
        let all = [lammah, proof, old]
        XCTAssertEqual(Set(AdminReportsView.shown(all, tab: .all, topic: .payment, me: "").map(\.id)), ["p", "o"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .all, topic: .lammah, me: "").map(\.id), ["l"])
        XCTAssertFalse(ReportReason.choices(for: .lammah).contains(ReportReason.notPaying),
                       "A Lammah has no money in it")
        XCTAssertTrue(ReportReason.choices(for: .qattah).contains(ReportReason.paidNotConfirmed))
    }

    // MARK: Needs you · bell · appeals · announcement end time

    func testNeedsYouListsNewMineAppealsAndTheAnnouncement() {
        var mine = report("m"); mine.handlerId = "sarah"
        var appeal = report("a"); appeal.reason = ReportReason.appeal
        let money = report("p")   // "A payment problem", nobody took it
        let showing = Announcement(id: "x", title: "Payments are slow", body: "", adminId: "s", adminName: "S",
                                   endsAt: base.addingTimeInterval(3600))
        let todos = AdminNeedsYou.todos(reports: [mine, appeal, money], announcements: [showing], me: "sarah", now: base)
        XCTAssertEqual(todos.map(\.kind), [.newReports, .appeals, .mine], "An announcement isn't a task")
        XCTAssertEqual(todos.first?.detail, "Nobody has taken them yet · 1 about money")
        XCTAssertEqual(todos.first(where: { $0.kind == .mine })?.goal, .reports(.mine))
        XCTAssertTrue(AdminNeedsYou.todos(reports: [], announcements: [], me: "sarah", now: base).isEmpty)
    }

    func testAnnouncementStopsShowingAtItsEndTime() {
        var a = Announcement(id: "x", title: "T", body: "", adminId: "s", adminName: "S",
                             endsAt: base.addingTimeInterval(60))
        XCTAssertTrue(a.isShowing(at: base))
        XCTAssertFalse(a.isShowing(at: base.addingTimeInterval(120)))
        a.endsAt = nil
        XCTAssertTrue(a.isShowing(at: base.addingTimeInterval(1_000_000)), "No end time: until an admin ends it")
        XCTAssertNotNil(AnnouncementLength.day.end(from: base))
        XCTAssertNil(AnnouncementLength.untilEnded.end(from: base))
    }

    func testImportantAnnouncementCantBeClosedOrPushedAway() {
        func make(_ id: String, _ minutes: Double, important: Bool = false) -> Announcement {
            var a = Announcement(id: id, title: id, body: "", adminId: "s", adminName: "S",
                                 createdAt: base.addingTimeInterval(minutes * 60))
            if important { a.setImportant(true) }
            return a
        }
        let old = make("important", 0, important: true), plain = make("plain", 5), newest = make("newest", 10)
        let all = [plain, old, newest]
        XCTAssertEqual(Announcement.forHome(all, hidden: [], at: base).map(\.id), ["important", "newest"])
        XCTAssertEqual(Announcement.forHome(all, hidden: ["important", "newest"], at: base).map(\.id), ["important"],
                       "Closed before it was made important: it comes back, and stays")
        var ended = old; ended.isActive = false
        XCTAssertTrue(Announcement.forHome([ended], hidden: [], at: base).isEmpty, "Ending it takes it away")
        var off = old; off.setImportant(false)
        XCTAssertTrue(Announcement.forHome([off], hidden: ["important"], at: base).isEmpty,
                      "Important off: members can close it again")
    }

    func testSwitchingImportantOnRemovesTheEndTime() throws {
        var a = Announcement(id: "x", title: "T", body: "", adminId: "s", adminName: "S",
                             endsAt: base.addingTimeInterval(60))
        a.setImportant(true)
        XCTAssertTrue(a.isShowing(at: base.addingTimeInterval(1_000_000)))
        let saved = #"{"id":"o","title":"T","body":"","adminId":"s","adminName":"S","isActive":true,"createdAt":0}"#
        XCTAssertFalse(try JSONDecoder().decode(Announcement.self, from: Data(saved.utf8)).isImportant,
                       "Announcements saved before this had no Important")
    }

    func testBellShowsOthersDecisionsAndCountsOnlyNewOnes() {
        var done = report("d", open: false, hoursAgo: 5, resolvedHoursAgo: 1)
        done.resolvedById = "fatima"; done.resolvedByName = "Fatima Ahmed"
        var mineDone = report("me", open: false, hoursAgo: 5, resolvedHoursAgo: 2)
        mineDone.resolvedById = "sarah"
        let fresh = report("n", hoursAgo: 0.5)
        let notices = AdminNeedsYou.notices(reports: [done, mineDone, fresh], announcements: [], me: "sarah", now: base)
        XCTAssertFalse(notices.contains { $0.reportId == "n" }, "New reports are in Needs you, not the bell")
        XCTAssertTrue(notices.contains { $0.kind == .resolved && $0.title == "Fatima Ahmed resolved a report" })
        XCTAssertFalse(notices.contains { $0.kind == .resolved && $0.reportId == "me" }, "Not my own decisions")
        XCTAssertEqual(AdminNeedsYou.unseenCount(notices, seenAt: base.addingTimeInterval(-7200)), 1)
    }

    func testAppealsHaveTheirOwnFilterAndReason() {
        var appeal = report("a"); appeal.reason = ReportReason.appeal
        XCTAssertTrue(appeal.isAppeal)
        XCTAssertEqual(AdminReportsView.shown([appeal, report("b")], tab: .all, topic: .appeal, me: "").map(\.id), ["a"])
        XCTAssertEqual(AdminService.appealReason("Kept: Didn't pay twice"), " Note from the team: Didn't pay twice")
        XCTAssertEqual(AdminService.appealReason("Restriction kept"), "")
    }

    // MARK: Questions (Ghufran's Ask a question, taken like a report)

    private func question(_ id: String) -> Report {
        var q = report(id); q.module = nil; q.groupId = nil; q.groupName = nil
        q.reason = "How do turns work?"; q.isQuestion = true
        return q
    }

    func testQuestionsHaveTheirOwnFilter() {
        let all = [question("q"), report("r")]
        XCTAssertEqual(AdminReportsView.shown(all, tab: .all, topic: .question, me: "").map(\.id), ["q"])
        XCTAssertEqual(question("q").noun, "question")
        XCTAssertEqual(report("r").noun, "report")
    }

    func testQuestionsAreTakenLikeReports() throws {
        var q = question("q")
        try AdminService.taking(&q, by: "fatima", name: "Fatima Ahmed")
        XCTAssertThrowsError(try AdminService.taking(&q, by: "sarah", name: "Sarah"), "Someone else has it")
        XCTAssertEqual(AdminReportsView.shown([q], tab: .mine, topic: .any, me: "fatima").map(\.id), ["q"])
    }

    func testNeedsYouCountsQuestionsSeparately() {
        let todos = AdminNeedsYou.todos(reports: [question("q"), report("r")], announcements: [], me: "sarah", now: base)
        XCTAssertEqual(todos.map(\.kind), [.newReports, .questions])
        XCTAssertEqual(todos.first?.title, "1 new report", "The question isn't counted as a report")
        var mine = question("m"); mine.handlerId = "sarah"
        let mineTodo = AdminNeedsYou.todos(reports: [mine], announcements: [], me: "sarah", now: base)
        XCTAssertEqual(mineTodo.first?.title, "1 question you're answering")
    }

    // MARK: Money taken by someone

    func testScamReportsTellTheReporterWhereToGo() {
        XCTAssertTrue(AdminService.moneyAdvice(reason: ReportReason.fakeProof, outcome: .restrict).contains("992"))
        XCTAssertTrue(AdminService.moneyAdvice(reason: ReportReason.notPaying, outcome: .warning).contains("bank"))
        XCTAssertEqual(AdminService.moneyAdvice(reason: ReportReason.fakeProof, outcome: .noAction), "",
                       "Nothing was wrong, so no advice")
        XCTAssertEqual(AdminService.moneyAdvice(reason: ReportReason.behaviour, outcome: .restrict), "")
    }

    // MARK: One appeal per restriction · lists without old items

    func testOneAppealPerRestriction() {
        var kept = report("k", open: false, hoursAgo: 2, resolvedHoursAgo: 1); kept.reason = ReportReason.appeal
        var older = report("o", open: false, hoursAgo: 900, resolvedHoursAgo: 899); older.reason = ReportReason.appeal
        let since = base.addingTimeInterval(-5 * 3600)
        XCTAssertEqual(AdminService.decidedAppeal([kept, older], restrictedSince: since)?.id, "k")
        XCTAssertNil(AdminService.decidedAppeal([older], restrictedSince: since),
                     "An appeal from an earlier restriction doesn't count")
    }

    func testBellDropsReportsSomeoneTook() {
        var taken = report("t", hoursAgo: 1); taken.handlerId = "fatima"
        let notices = AdminNeedsYou.notices(reports: [taken, report("n")], announcements: [], me: "sarah", now: base)
        XCTAssertTrue(notices.isEmpty, "New and taken reports are both in Needs you / Reports")
    }

    func testOverviewListMatchesReportsNew() {
        var taken = report("t"); taken.handlerId = "sarah"
        XCTAssertEqual(AdminOverviewViewModel.newestOpen([taken, report("n")], limit: 5).map(\.id), ["n"])
    }

    // MARK: Report a problem asks who it's about

    func testReportsAboutAPersonAskWho() {
        XCTAssertTrue(ReportReason.isAboutPerson(ReportReason.notPaying))
        XCTAssertTrue(ReportReason.needsPerson(ReportReason.behaviour))
        XCTAssertFalse(ReportReason.needsPerson(ReportReason.fakeProof), "Can be sent without a name")
        XCTAssertFalse(ReportReason.isAboutPerson(ReportReason.wrongInfo), "About the group, not one person")
    }

    // MARK: Reports · Appeals · Questions, then New · Mine · Done

    func testKindsKeepReportsAppealsAndQuestionsApart() {
        var appeal = report("a"); appeal.reason = ReportReason.appeal
        let ask = question("q")
        let problem = report("r")
        var done = report("d", open: false, resolvedHoursAgo: 1)
        done.resolvedAt = base
        let all = [appeal, ask, problem, done]
        XCTAssertEqual(AdminReportsView.shown(all, tab: .new, topic: .any, me: "", kind: .reports).map(\.id), ["r"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .new, topic: .any, me: "", kind: .appeals).map(\.id), ["a"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .new, topic: .any, me: "", kind: .questions).map(\.id), ["q"])
        XCTAssertEqual(AdminReportsView.shown(all, tab: .done, topic: .any, me: "", kind: .reports).map(\.id), ["d"])
    }

    func testNeedsYouOpensTheRightKind() {
        var appeal = report("a"); appeal.reason = ReportReason.appeal
        let todos = AdminNeedsYou.todos(reports: [appeal, question("q")], announcements: [], me: "s", now: base)
        XCTAssertEqual(todos.first { $0.kind == .appeals }?.goal, .reports(.new, .appeals))
        XCTAssertEqual(todos.first { $0.kind == .questions }?.goal, .reports(.new, .questions))
    }

    // MARK: Remind the host

    func testRemindTheHostOnlyForAWrongAmountOnce() {
        var unconfirmed = report("u"); unconfirmed.reason = ReportReason.paidNotConfirmed
        XCTAssertFalse(AdminService.canRemindHost(unconfirmed, hostId: "host"), "The receiver answers, not the host")
        var paid = report("p"); paid.reason = ReportReason.wrongAmount
        XCTAssertTrue(AdminService.canRemindHost(paid, hostId: "host"))
        XCTAssertFalse(AdminService.canRemindHost(paid, hostId: paid.reporterId), "The host reported it")
        paid.hostRemindedAt = base
        XCTAssertFalse(AdminService.canRemindHost(paid, hostId: "host"), "Only once")
        var rude = report("b"); rude.reason = ReportReason.behaviour
        XCTAssertFalse(AdminService.canRemindHost(rude, hostId: "host"))
        XCTAssertFalse(AdminService.hostReminderText(report: report("x"), groupName: "Family").contains("Maryam"),
                       "The host isn't told who reported it")
    }

    // MARK: Banner while the app is open

    func testBenahTeamMessagesShowAPrivateBanner() {
        let outcome = AppNotification(id: "n", kind: .general, module: .jamiya, title: "We looked at your report",
                                      body: "Ali was restricted", referenceId: AdminService.adminMessageReference)
        XCTAssertTrue(DeviceNotificationContent.isShown(outcome))
        XCTAssertFalse(DeviceNotificationContent.make(for: outcome)?.body.contains("Ali") ?? true,
                       "The banner never shows what was decided")
    }

    func testWhatAnAdminDoesToAGroupShowsABannerInEveryFeature() {
        for module in Module.allCases {
            let note = AppNotification(id: "n", kind: .general, module: module, title: "Family was closed",
                                       body: "A Benah administrator closed it. Reason: spam", groupId: "g",
                                       referenceId: AdminService.adminActionReference)
            let text = DeviceNotificationContent.make(for: note)
            XCTAssertEqual(text?.title, "\(module.displayName) update")
            XCTAssertEqual(text?.body, "Family was closed", "never the reason")
        }
    }

    func testAPaymentThatDidntArriveIsNotCalledANewQattah() {
        let note = AppNotification(id: "n", kind: .paymentDue, module: .qattah,
                                   title: "Benah's team decided Huda didn't receive your payment", body: "Dinner",
                                   groupId: "q", referenceId: QattahPaymentService.paymentReference("p1"))
        XCTAssertEqual(DeviceNotificationContent.make(for: note)?.title, "Qattah payment")
    }

    // MARK: Banners on the administrator's phone

    func testNewReportsAppealsAndQuestionsAreAnnouncedOnce() {
        var appeal = report("a"); appeal.reason = ReportReason.appeal
        var taken = report("t"); taken.handlerId = "fatima"
        let items = AdminAlert.newItems([report("r"), appeal, question("q"), taken, report("old", hoursAgo: 1)], me: "sarah")
        XCTAssertFalse(items.contains { $0.reportId == "t" }, "someone is already on it")
        let now = items.first { $0.reportId == "r" }?.date ?? base
        let fresh = AdminAlert.toAnnounce(items, seen: [], now: now)
        XCTAssertEqual(Set(fresh.map(\.kind)), [.newReport, .newAppeal, .newQuestion])
        XCTAssertFalse(fresh.contains { $0.reportId == "old" }, "old ones stay in Needs you")
        XCTAssertTrue(AdminAlert.toAnnounce(items, seen: Set(fresh.map(AdminAlert.key)), now: now).isEmpty)
        let ask = AdminAlert.alerts(for: fresh).first { $0.link.kind == .newQuestion }
        XCTAssertEqual(ask?.title, "New question")
        XCTAssertFalse(ask?.body.contains("turns") ?? true, "never what the member wrote")
    }

    func testSeveralReportsAtOnceAreOneBanner() {
        let one = AdminAlert.alerts(for: AdminAlert.newItems([report("r1")], me: "sarah"))
        XCTAssertEqual(one.map(\.link), [AdminLink(kind: .newReport, reportId: "r1")])
        let two = AdminAlert.alerts(for: AdminAlert.newItems([report("r1"), report("r2")], me: "sarah"))
        XCTAssertEqual(two.count, 1)
        XCTAssertTrue(two[0].body.hasSuffix(", and 1 more"))
        XCTAssertNil(two[0].link.reportId, "opens the list, not only one of them")
    }

    func testABannerIsNotRepeatedWhenItsTextChanges() {
        let before = AdminNotice(kind: .pauseEnded, date: base, title: "Jam'iya is working again", detail: "no new reports since")
        let after = AdminNotice(kind: .pauseEnded, date: base, title: "Jam'iya is working again", detail: "1 new report since")
        XCTAssertNotEqual(before.id, after.id)
        XCTAssertEqual(AdminAlert.key(before), AdminAlert.key(after))
    }

    func testOnlyWhatNeedsAnAdminPopsUp() {
        func pops(_ kind: AdminNotice.Kind, asks: Bool = false) -> Bool {
            AdminAlert.needsAnAdmin(AdminNotice(kind: kind, date: base, title: "", detail: "", asks: asks))
        }
        XCTAssertTrue(pops(.newReport))
        XCTAssertTrue(pops(.newAppeal))
        XCTAssertTrue(pops(.newQuestion))
        XCTAssertTrue(pops(.pauseByAdmin, asks: true), "the super admin has to answer")
        XCTAssertFalse(pops(.pauseByAdmin), "only information: it's in the bell")
        XCTAssertFalse(pops(.resolved))
        XCTAssertTrue(pops(.pauseEnded), "check that it really works again")
        XCTAssertFalse(pops(.announcementEnded))
    }

    /// Profile → Preferences: a switched-off kind isn't in the bell; new work always comes through.
    func testPreferencesSwitchesChooseWhatTheBellShows() throws {
        let name = "AdminNoticePrefsTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(AdminNoticePrefs.wants(.resolved, in: defaults), "everything is on at first")
        defaults.set(false, forKey: AdminNoticePrefs.resolvedKey)
        XCTAssertFalse(AdminNoticePrefs.wants(.resolved, in: defaults))
        XCTAssertTrue(AdminNoticePrefs.wants(.announcementEnded, in: defaults), "each switch is on its own")
        // Saved when pauses still had a switch: it doesn't hide them any more.
        defaults.set(false, forKey: "benah.admin.notice.pauses")
        XCTAssertTrue(AdminNoticePrefs.wants(.pauseEnded, in: defaults))
        XCTAssertTrue(AdminNoticePrefs.wants(.pauseByAdmin, in: defaults))
        XCTAssertTrue(AdminNoticePrefs.wants(.newReport, in: defaults))
    }

    @MainActor
    func testTappingAnAdminBannerRemembersItsReport() {
        let router = NotificationRouter.shared
        router.pendingJamiyaId = nil
        router.open(userInfo: ["adminKind": "newReport", "reportId": "r1", "groupId": "", "module": ""])
        XCTAssertEqual(router.pendingAdmin, AdminLink(kind: .newReport, reportId: "r1"))
        XCTAssertNil(router.pendingJamiyaId)
        router.pendingAdmin = nil
    }

    // MARK: Group under review

    func testReviewMessageSaysWhyYouCantJoin() {
        XCTAssertEqual(GroupReviewError.underReview.errorDescription, GroupReview.blockedMessage)
        XCTAssertTrue(GroupReview.blockedMessage.contains("under review"))
    }

    func testReviewIsOnlyOfferedWhileNewPeopleCanGetIn() {
        func jamiya(_ status: Jamiya.Status) -> AdminGroup {
            var j = Jamiya(id: "j", name: "Family", hostId: "h", memberIds: ["h", "a"], memberCount: 3,
                           monthlyContribution: Money(dinars: 50), joinCode: "J-TEST1")
            j.status = status
            return AdminGroup(source: .jamiya(j))
        }
        XCTAssertTrue(jamiya(.waiting).takesNewPeople)
        XCTAssertFalse(jamiya(.active).takesNewPeople, "nobody can join once it has started")
        XCTAssertFalse(jamiya(.completed).takesNewPeople)

        var split = Qattah(id: "q", title: "Dinner", kind: .equal, hostId: "h", participantIds: ["h", "a"])
        split.total = Money(dinars: 10)
        split.shares = ["h": Money(dinars: 5), "a": Money(dinars: 5)]
        split.paid = ["h": Money(dinars: 5)]
        XCTAssertTrue(AdminGroup(source: .qattah(split)).takesNewPeople, "the host can still add people")
        split.paid["a"] = Money(dinars: 1)
        XCTAssertFalse(AdminGroup(source: .qattah(split)).takesNewPeople, "someone paid, so the people are fixed")
    }

    // MARK: Emergency controls (28 Dec)

    func testSecurityPauseStopsOnlyNewAccountsAndEndsByItself() {
        var status = FeatureStatus()
        status.setPause(.jamiya, ModulePause(create: true, join: false, until: base.addingTimeInterval(3600),
                                             reason: .security, note: nil, byName: "Sarah", startedAt: base))
        let newAccount = base.addingTimeInterval(-2 * 24 * 3600)
        let oldAccount = base.addingTimeInterval(-60 * 24 * 3600)
        XCTAssertTrue(status.blocks(.jamiya, .create, accountCreatedAt: newAccount, now: base))
        XCTAssertFalse(status.blocks(.jamiya, .create, accountCreatedAt: oldAccount, now: base), "Real members carry on")
        XCTAssertFalse(status.blocks(.jamiya, .join, accountCreatedAt: newAccount, now: base), "Only creating was paused")
        XCTAssertFalse(status.blocks(.jamiya, .create, accountCreatedAt: newAccount, now: base.addingTimeInterval(3601)),
                       "It ends by itself")
        XCTAssertFalse(status.blocks(.lammah, .create, accountCreatedAt: newAccount, now: base))
    }

    func testTechnicalPauseStopsEveryone() {
        var status = FeatureStatus()
        status.setPause(.qattah, ModulePause(create: true, join: true, until: nil, reason: .technical,
                                             note: "Wrong totals", byName: nil, startedAt: base))
        XCTAssertTrue(status.blocks(.qattah, .join, accountCreatedAt: base.addingTimeInterval(-400 * 24 * 3600), now: base))
        XCTAssertTrue(PauseCheck.message(status.pause(.qattah), module: .qattah, action: .create).contains("Wrong totals"))
    }

    func testOnlyTheSuperAdminChoosesLongPauses() {
        XCTAssertEqual(PauseLength.choices(superAdmin: false), [.hour])
        XCTAssertEqual(PauseLength.choices(superAdmin: true), [.hour, .day, .untilEnded])
    }

    /// A report sent a few minutes ago, by its own member, in its own group.
    private func recent(_ i: Int, group: String? = nil, from: String? = nil, about: String? = nil) -> Report {
        var r = report("s\(i)", hoursAgo: 0.1 + Double(i) / 100)
        r.reporterId = from ?? "r\(i)"; r.reporterName = from ?? "Member \(i)"
        r.groupId = group ?? "g\(i)"; r.groupName = group ?? "Group \(i)"
        r.aboutUserId = about; r.aboutName = about
        return r
    }

    func testManyReportsInAnHourOpenTheirOwnPage() {
        let seven = (0..<7).map { recent($0, group: $0 < 5 ? "Family circle" : "Work") }
        let todo = AdminNeedsYou.todos(reports: seven, announcements: [], me: "sarah", now: base).first
        XCTAssertEqual(todo?.kind, .spike)
        XCTAssertEqual(todo?.detail, "5 of 7 about Family circle · 7 not taken yet")
        XCTAssertEqual(todo?.goal, .spike(.jamiya, since: seven[6].createdAt), "From the oldest one it counted")
    }

    func testTheSpikeGoesAwayOnceEveryReportIsTaken() {
        var five = (0..<5).map { recent($0) }
        for i in 0..<4 { five[i].handlerId = "fatima" }
        XCTAssertEqual(AdminReportSpike.current(.jamiya, in: five, me: "sarah", now: base)?.waiting.count, 1)
        five[4].status = .resolved
        XCTAssertNil(AdminReportSpike.current(.jamiya, in: five, me: "sarah", now: base))
        XCTAssertNil(AdminReportSpike.current(.jamiya, in: (0..<4).map { recent($0) }, me: "sarah", now: base), "4 isn't many")
    }

    func testASpikeSaysWhatTheReportsHaveInCommon() {
        func pattern(_ reports: [Report]) -> AdminReportSpike.Pattern {
            AdminReportSpike(.jamiya, in: reports, since: base.addingTimeInterval(-3600), me: "sarah").pattern
        }
        XCTAssertEqual(pattern((0..<5).map { recent($0) }), .spread)
        XCTAssertEqual(pattern((0..<5).map { recent($0, group: "Work", from: "Maryam") }), .oneSender("Maryam", count: 5),
                       "One member sending many isn't the group's fault")
        XCTAssertEqual(pattern((0..<5).map { recent($0, about: $0 < 3 ? "Ali" : nil) }), .onePerson("Ali", count: 3))
        XCTAssertEqual(pattern((0..<6).map { recent($0, group: $0 < 3 ? "A" : "B") }), .spread, "Half isn't most")
    }

    /// 31 Dec (Sarah): take the report before the group's controls; one admin per group.
    func testASpikeLeavesAGroupAnotherAdminIsHandling() {
        var all = (0..<6).map { recent($0, group: $0 < 4 ? "A" : "B") }
        func spike(_ me: String) -> AdminReportSpike {
            AdminReportSpike(.jamiya, in: all, since: base.addingTimeInterval(-3600), me: me)
        }
        XCTAssertEqual(spike("sarah").groups.map(\.control), [.takeFirst, .takeFirst])
        // Taken from an older report about A, sent before this hour.
        var older = report("older", hoursAgo: 5)
        older.groupId = "A"; older.handlerId = "fatima"; older.handlerName = "Fatima"
        all.append(older)
        XCTAssertEqual(spike("sarah").groups.map(\.control), [.handled(by: "Fatima"), .takeFirst])
        XCTAssertEqual(spike("sarah").takeable.map(\.groupId), ["B", "B"])
        XCTAssertEqual(spike("fatima").groups.map(\.control), [.allowed, .takeFirst])
        XCTAssertEqual(spike("fatima").takeable.count, 6, "She has A already")
        for i in 4..<6 { all[i].handlerId = "sarah" }
        XCTAssertNil(AdminReportSpike.current(.jamiya, in: all, me: "sarah", now: base), "Nothing left she can take")
        XCTAssertNotNil(AdminReportSpike.current(.jamiya, in: all, me: "fatima", now: base))
    }

    func testASpikeListsTheMostReportedGroupFirst() {
        let spike = AdminReportSpike(.jamiya, in: (0..<5).map { recent($0, group: $0 == 0 ? "A" : "B") },
                                     since: base.addingTimeInterval(-3600), me: "sarah")
        XCTAssertEqual(spike.groups.map(\.name), ["B", "A"])
        XCTAssertEqual(spike.groups.map(\.reports.count), [4, 1])
    }

    func testNeedsYouWatchesAfterAPauseEnds() {
        var status = FeatureStatus()
        var ended = ModulePause(create: false, join: false, until: nil, reason: .technical, note: nil,
                                byName: nil, startedAt: base.addingTimeInterval(-7200))
        ended.endedAt = base.addingTimeInterval(-3600)
        status.setPause(.jamiya, ended)
        // It's news, so it's in the bell, not in Needs you.
        XCTAssertTrue(AdminNeedsYou.todos(reports: [], announcements: [], me: "sarah", now: base, features: status).isEmpty)
        let notices = AdminNeedsYou.notices(reports: [], announcements: [], me: "sarah", now: base, features: status)
        XCTAssertEqual(notices.map(\.kind), [.pauseEnded])
        XCTAssertEqual(notices.first?.title, "Jam'iya is working again")
    }

    func testAnotherAdminsPauseRequestReachesOnlyTheSuperAdmin() {
        var status = FeatureStatus()
        var p = ModulePause(create: true, join: false, until: base.addingTimeInterval(1800), reason: .technical,
                            note: nil, byName: "Fatima Ahmed", startedAt: base.addingTimeInterval(-600), onlyNew: true)
        p.byId = "fatima"
        p.wantsLonger = true
        p.wantsEveryone = true
        status.setPause(.qattah, p)
        XCTAssertEqual(status.pause(.qattah)?.askText, "for longer and for everyone")
        XCTAssertTrue(status.pause(.qattah)?.onlyNewAccounts ?? false, "Who is its own choice, not only the reason")
        let todos = AdminNeedsYou.todos(reports: [], announcements: [], me: "sarah", now: base, features: status, superAdmin: true)
        XCTAssertEqual(todos.map(\.kind), [.pauseRequest])
        let notices = AdminNeedsYou.notices(reports: [], announcements: [], me: "sarah", now: base, features: status, superAdmin: true)
        XCTAssertEqual(notices.first?.kind, .pauseByAdmin)
        XCTAssertEqual(notices.first?.module, .qattah)
        XCTAssertTrue(AdminNeedsYou.todos(reports: [], announcements: [], me: "sarah", now: base, features: status).isEmpty,
                      "A normal admin doesn't get it")
        XCTAssertTrue(AdminNeedsYou.notices(reports: [], announcements: [], me: "fatima", now: base, features: status, superAdmin: true).isEmpty,
                      "Not about your own pause")
    }

    func testHandlingAReportAndAQuestionOpensAll() {
        var mine = report("m"); mine.handlerId = "sarah"
        var ask = report("q"); ask.handlerId = "sarah"; ask.reason = "Test"; ask.isQuestion = true
        let todos = AdminNeedsYou.todos(reports: [mine, ask], announcements: [], me: "sarah", now: base)
        XCTAssertEqual(todos.first { $0.kind == .mine }?.goal, .reports(.mine, .all))
    }

    func testTwoSpikesAreTwoRows() {
        var many = (0..<5).map { report("j\($0)", hoursAgo: 0.1) }
        many += (0..<5).map { i -> Report in var r = report("q\(i)", hoursAgo: 0.1); r.module = .qattah; return r }
        let spikes = AdminNeedsYou.todos(reports: many, announcements: [], me: "sarah", now: base).filter { $0.kind == .spike }
        XCTAssertEqual(Set(spikes.map(\.id)).count, spikes.count)
    }
}

// MARK: - Pause confirm word

@MainActor
final class PauseConfirmTests: XCTestCase {
    func testConfirmWordIgnoresCapitalsAndApostrophes() {
        XCTAssertEqual(AdminPauseSheet.lettersOnly("jam'iya"), AdminPauseSheet.lettersOnly("JAM'IYA"))
        XCTAssertEqual(AdminPauseSheet.lettersOnly("JAM\u{2019}IYA"), "JAMIYA")   // the iPhone's curly apostrophe
        XCTAssertEqual(AdminPauseSheet.lettersOnly("jamiya"), "JAMIYA")
        XCTAssertNotEqual(AdminPauseSheet.lettersOnly("lammah"), AdminPauseSheet.lettersOnly("QATTAH"))
    }
}

// MARK: - Wrong information, waiting groups, What's happening

@MainActor
final class AdminGroupCheckTests: XCTestCase {
    func testWrongInformationCanAskTheHostToo() {
        let r = Report(id: "w", reporterId: "r", reporterName: "Maryam", module: .lammah, groupId: "g",
                       groupName: "Beach day", aboutUserId: nil, aboutName: nil, reason: ReportReason.wrongInfo)
        XCTAssertTrue(AdminService.canRemindHost(r, hostId: "host"))
        XCTAssertTrue(AdminService.hostReminderText(report: r, groupName: "Beach day").contains("details"))
    }

    func testOnlyReportsAboutAPersonStayWhenTheGroupIsDeleted() {
        func r(_ reason: String, about: String? = nil) -> Report {
            Report(id: reason, reporterId: "r", reporterName: "Maryam", module: .jamiya, groupId: "g",
                   groupName: "Family", aboutUserId: about, aboutName: nil, reason: reason)
        }
        XCTAssertTrue(AdminService.mattersWithoutGroup(r(ReportReason.fakeProof)), "a scammer is still on Benah")
        XCTAssertTrue(AdminService.mattersWithoutGroup(r(ReportReason.behaviour, about: "x")))
        XCTAssertFalse(AdminService.mattersWithoutGroup(r(ReportReason.wrongInfo)))
        XCTAssertFalse(AdminService.mattersWithoutGroup(r(ReportReason.wrongAmount)))
    }

    func testAWaitingJamiyaOffersNoMoneyReasons() {
        // No money yet (a waiting Jam'iya, or a Lammah): nothing mentions payments.
        XCTAssertEqual(ReportReason.groupReasons(hasMoney: false),
                       [ReportReason.fakeGroup, ReportReason.wrongInfo, ReportReason.other])
        XCTAssertEqual(ReportReason.personReasons(hasMoney: false), [ReportReason.other])
        // 31 Dec: in a Lammah a member can report a stranger; the host removes them without us.
        XCTAssertEqual(ReportReason.personReasons(hasMoney: false, module: .lammah), [ReportReason.stranger, ReportReason.other])
        XCTAssertEqual(ReportReason.personReasons(hasMoney: false, byHost: true, module: .lammah), [ReportReason.other])
        XCTAssertFalse(ReportReason.personReasons(hasMoney: true).contains(ReportReason.behaviour),
                       "No chat in Benah: behaviour can't be checked, so it isn't offered")
        XCTAssertTrue(ReportReason.personReasons(hasMoney: true).contains(ReportReason.notPaying))
        // 31 Dec: a member can say "I paid but it isn't confirmed"; the host can't.
        XCTAssertTrue(ReportReason.personReasons(hasMoney: true).contains(ReportReason.paidNotConfirmed))
        XCTAssertFalse(ReportReason.personReasons(hasMoney: true, byHost: true).contains(ReportReason.paidNotConfirmed))
        XCTAssertTrue(ReportReason.groupReasons(hasMoney: true).contains(ReportReason.wrongAmount))
    }

    func testWhatsHappeningListsJamiyaPaymentsNewestFirst() {
        var j = Jamiya(id: "j", name: "Family", hostId: "a", memberIds: ["a", "b", "c"], memberCount: 3,
                       monthlyContribution: Money(fils: 50_000), joinCode: "J-1", startDate: .now)
        let old = JamiyaPayment(id: "p1", kind: .share, round: 1, memberId: "b", payerId: "b", receiverId: "a",
                                method: .cash, status: .confirmed, sentAt: Date(timeIntervalSince1970: 100))
        let new = JamiyaPayment(id: "p2", kind: .share, round: 1, memberId: "c", payerId: "c", receiverId: "a",
                                method: .benefitPay, status: .rejected, sentAt: Date(timeIntervalSince1970: 200))
        j.status = .active
        j.payments = ["p1": old, "p2": new]
        let names = ["a": "Ali", "b": "Bader", "c": "Huda"]
        let events = AdminGroupActivity.events(for: AdminGroup(source: .jamiya(j)), receipts: []) { names[$0] ?? "?" }
        XCTAssertEqual(events.first?.text, "Huda paid Ali")
        XCTAssertTrue(events.first?.isWarning ?? false, "Ali said it didn't arrive")
        XCTAssertEqual(events.count, 2)
    }
}

@MainActor
final class SavedRepliesTests: XCTestCase {
    func testSavedRepliesAreShortAndSayBenahDoesntMoveMoney() {
        XCTAssertFalse(AdminService.savedReplies.isEmpty)
        XCTAssertTrue(AdminService.savedReplies.allSatisfy { $0.text.count <= 500 }, "a reply is at most 500 characters")
        XCTAssertTrue(AdminService.savedReplies.first?.text.contains("doesn't hold or send money") ?? false)
    }

    func testTheHostGetsTheirOwnReadyLines() {
        let host = AdminNoteTemplates.forMember(reason: ReportReason.fakeProof, module: .qattah, byHost: true)
        let member = AdminNoteTemplates.forMember(reason: ReportReason.fakeProof, module: .qattah, byHost: false)
        XCTAssertEqual(host.first, "Says they paid me, but it didn't arrive")
        XCTAssertFalse(member.contains("Says they paid me, but it didn't arrive"))
        XCTAssertEqual(AdminNoteTemplates.forMember(reason: ReportReason.other, module: .jamiya, byHost: true),
                       [AdminNoteTemplates.disagree])
        XCTAssertTrue(AdminNoteTemplates.afterColon(AdminNoteTemplates.disagree).hasPrefix("two members"))
    }

    func testReadyReasonsAreMadeForEachFeature() {
        let qattah = AdminNoteTemplates.forMember(reason: ReportReason.wrongAmount, module: .qattah)
        XCTAssertTrue(qattah.contains("I was charged for something I didn't order"))
        let lammah = AdminNoteTemplates.forMember(reason: ReportReason.wrongInfo, module: .lammah)
        XCTAssertEqual(lammah, ["The place is wrong or doesn't exist", "Wrong date or time"])
        XCTAssertTrue(AdminNoteTemplates.forMember(reason: ReportReason.notPaying, module: .jamiya)
            .contains("Stopped paying after receiving the payout"))
        XCTAssertTrue(AdminNoteTemplates.forMember(reason: ReportReason.other, module: .jamiya).isEmpty,
                      "Something else: the member writes it")
        XCTAssertEqual(AdminNoteTemplates.afterColon("Wrong date or time"), "wrong date or time")
        XCTAssertFalse(AdminNoteTemplates.behaviour.contains { $0.contains("Rude") })
    }

    /// The same person again for a different problem, never the same problem twice while it's open.
    func testReportingTheSamePersonAgain() {
        func sent(_ reason: String, about: String = "zainab", details: String = "", payment: String? = nil,
                  status: Report.Status = .open) -> Report {
            Report(id: UUID().uuidString, reporterId: "me", reporterName: "Me", aboutUserId: about,
                   paymentId: payment, reason: reason, details: details, status: status)
        }
        let mine = [sent(ReportReason.notPaying), sent(ReportReason.other, details: "Uses a fake name")]
        XCTAssertTrue(mine.hasOpenReport(about: "zainab", reason: ReportReason.notPaying))
        XCTAssertFalse(mine.hasOpenReport(about: "zainab", reason: ReportReason.fakeProof), "A different problem")
        XCTAssertFalse(mine.hasOpenReport(about: "ali", reason: ReportReason.notPaying), "A different person")
        XCTAssertFalse(mine.hasOpenReport(about: "zainab", reason: ReportReason.other, details: "Left the group"))
        XCTAssertTrue(mine.hasOpenReport(about: "zainab", reason: ReportReason.other, details: " uses a fake name "))
        XCTAssertEqual(mine.openReports(about: "zainab").count, 2)
        XCTAssertFalse([sent(ReportReason.notPaying, status: .resolved)].hasOpenReport(about: "zainab", reason: ReportReason.notPaying))
        XCTAssertFalse([sent(ReportReason.fakeProof, payment: "p1")].hasOpenReport(about: "zainab", reason: ReportReason.fakeProof),
                       "A payment's report has its own limit")
    }
}
