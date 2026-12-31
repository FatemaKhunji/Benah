// QattahHomeSectionsTests.swift
// What the Qattah tab shows: which section a Qattah is in, its amount and badge, the circles,
// and what's left of a receipt item. Every kind, for the host and for someone in it.

import XCTest
@testable import Benah

final class QattahHomeSectionsTests: XCTestCase {
    private func qattah(_ kind: Qattah.Kind, id: String = "q", people: [String] = ["host", "sara", "ali"]) -> Qattah {
        var q = Qattah(id: id, title: "Dinner", kind: kind, hostId: "host", participantIds: people)
        switch kind {
        case .equal, .custom:
            q.total = Money(fils: 9000)
            for person in people { q.shares[person] = Money(fils: 9000 / people.count) }
            q.paid = ["host": q.shares["host"] ?? .zero]
        case .itemised:
            q.total = Money(fils: 6000)
            q.items = [ReceiptItem(id: "a", name: "Pizza", unitPrice: Money(fils: 2000), quantity: 3)]
        case .target: q.target = Money(fils: 30_000)
        case .flexible: break
        }
        return q
    }

    private func sections(_ qattahs: [Qattah], _ me: String) -> QattahHomeSections {
        QattahHomeViewModel.makeSections(from: qattahs, uid: me)
    }

    private func row(_ qattah: Qattah, _ me: String) -> QattahRow? {
        let all = sections([qattah], me)
        return (all.organise + all.takePart + all.completed).first
    }

    private func waiting(_ person: String, _ fils: Int) -> [String: QattahPayment] {
        ["p": QattahPayment(id: "p", payerId: person, amount: Money(fils: fils), method: .cash, sentAt: .now)]
    }

    // MARK: Sections

    func testEveryKindIsInOneSectionByRole() {
        for kind in Qattah.Kind.allCases {
            var q = qattah(kind)
            XCTAssertEqual(sections([q], "host").organise.count, 1, "\(kind)")
            XCTAssertTrue(sections([q], "host").takePart.isEmpty, "\(kind)")
            // Paid or not, a member's is in the same place.
            XCTAssertEqual(sections([q], "sara").takePart.count, 1, "\(kind)")
            XCTAssertTrue(sections([q], "sara").organise.isEmpty, "\(kind)")
            q.status = .closed
            for me in ["host", "sara"] {
                let done = sections([q], me)
                XCTAssertEqual(done.completed.count, 1, "\(kind) \(me)")
                XCTAssertTrue(done.organise.isEmpty && done.takePart.isEmpty, "\(kind) \(me)")
            }
        }
    }

    func testTheFilterAlsoCountsCompleted() {
        var closed = Qattah.Kind.allCases.map { qattah($0, id: "\($0)") }
        for i in closed.indices { closed[i].status = .closed }
        let all = sections(closed, "sara")
        XCTAssertEqual(all.only(.all).completed.count, 5)
        XCTAssertEqual(all.only(.splits).completed.count, 3)
        XCTAssertEqual(all.only(.collections).completed.count, 2)
    }

    func testRemovedOnesAreGone() {
        var q = qattah(.equal)
        q.status = .closed
        q.hiddenFor = ["sara"]
        XCTAssertTrue(sections([q], "sara").isEmpty)
        XCTAssertEqual(sections([q], "host").completed.count, 1)
    }

    // MARK: Badges

    func testTheHostHasNoBadgeUnlessThereIsAPaymentToCheck() {
        for kind in Qattah.Kind.allCases {
            var q = qattah(kind)
            // Never unpaid, no Open. In a collection the host can give too.
            XCTAssertEqual(row(q, "host")?.badge, q.isCollection ? .notContributed : nil, "\(kind)")
            q.payments = waiting("sara", 1000)
            XCTAssertEqual(row(q, "host")?.badge, .toCheck, "\(kind)")
            q.payments = nil
            q.status = .closed
            XCTAssertNil(row(q, "host")?.badge, "\(kind): no Closed")
        }
    }

    func testAMemberSeesTheirPayment() {
        for kind in [Qattah.Kind.equal, .custom, .itemised] {
            var q = qattah(kind)
            XCTAssertEqual(row(q, "sara")?.badge, .unpaid, "\(kind)")
            q.payments = waiting("sara", 1000)
            XCTAssertEqual(row(q, "sara")?.badge, .sent, "\(kind)")
            q.payments = nil
            q.shares["sara"] = Money(fils: 2000)
            q.paid["sara"] = Money(fils: 2000)
            XCTAssertEqual(row(q, "sara")?.badge, .paid, "\(kind)")
        }
    }

    func testACollectionSaysIfIGaveSomething() {
        for kind in [Qattah.Kind.target, .flexible] {
            for me in ["host", "sara"] {
                var q = qattah(kind)
                q.paid["ali"] = Money(fils: 500)
                XCTAssertEqual(row(q, me)?.badge, .notContributed, "\(kind) \(me): voluntary, never unpaid")
                q.paid[me] = Money(fils: 1000)
                XCTAssertEqual(row(q, me)?.badge, .contributed, "\(kind) \(me)")
                q.paid[me] = nil
                q.status = .closed
                XCTAssertNil(row(q, me)?.badge, "\(kind) \(me): too late to give")
                q.paid[me] = Money(fils: 1000)
                XCTAssertEqual(row(q, me)?.badge, .contributed, "\(kind) \(me): closed")
            }
            var q = qattah(kind)
            q.payments = waiting("sara", 1000)
            XCTAssertEqual(row(q, "sara")?.badge, .sent, "only counts once the host confirms it")
            q.payments?["p"]?.status = .rejected
            XCTAssertEqual(row(q, "sara")?.badge, .notContributed)
        }
    }

    func testOnesILeftAreGone() {
        var q = qattah(.target)
        q.leftIds = ["sara"]
        XCTAssertTrue(sections([q], "sara").isEmpty)
        XCTAssertEqual(sections([q], "ali").takePart.count, 1)
        XCTAssertEqual(q.everyone, ["host", "ali"])
    }

    func testAFinishedReceiptIChoseNothingFromIsNotUnpaid() {
        var q = qattah(.itemised)
        q.status = .closed
        XCTAssertNil(row(q, "sara")?.badge)
    }

    // MARK: Amounts

    func testAReceiptShowsWhatIsPaidUntilIChoose() throws {
        var q = qattah(.itemised)
        q.paid["ali"] = try q.choose(["a": ReceiptItem.partsPerPiece], by: "ali")
        XCTAssertEqual(row(q, "sara")?.amount, "BHD 2.000")
        XCTAssertEqual(row(q, "sara")?.note, "of 6.000 paid")
        // Chosen and sent, not confirmed yet: my own share.
        let due = try q.choose(["a": ReceiptItem.partsPerPiece * 2], by: "sara")
        XCTAssertEqual(row(q, "sara")?.amount, due.formatted())
        XCTAssertEqual(row(q, "sara")?.note, "your share")
        q.paid["sara"] = due
        XCTAssertEqual(row(q, "sara")?.note, "you paid")
    }

    // MARK: People and items

    func testEveryoneIsTheHostFirstAndTheInvitedLast() {
        var q = qattah(.target, people: ["sara", "ali", "host", "noor"])
        q.invitedIds = ["sara"]
        XCTAssertEqual(q.everyone, ["host", "ali", "noor", "sara"])
        var split = qattah(.custom, people: ["host", "sara", "ali", "noor"])
        split.shares["noor"] = .zero
        XCTAssertEqual(split.everyone.count, 4, "someone who owes nothing is still in it")
    }

    func testItemsSayOnlyWhatIsLeft() throws {
        var q = qattah(.itemised)
        let piece = ReceiptItem.partsPerPiece
        XCTAssertEqual(q.leftText(of: q.items[0]), "3 left")
        _ = try q.choose(["a": piece * 2], by: "sara")
        XCTAssertEqual(q.leftText(of: q.items[0]), "1 left")
        _ = try q.choose(["a": piece / 2], by: "ali")
        XCTAssertEqual(q.leftText(of: q.items[0]), "½ left")
        _ = try q.choose(["a": piece / 2], by: "host")
        XCTAssertEqual(q.leftText(of: q.items[0]), "All chosen")
        // An older receipt the host divided: nobody chose from it.
        q.picks = [:]
        XCTAssertNil(q.leftText(of: q.items[0]))
    }
}
