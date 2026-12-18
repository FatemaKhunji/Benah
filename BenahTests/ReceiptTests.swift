// ReceiptTests.swift
// Receipt bills (R1–R4): reading the lines of a receipt, and working out each person's
// share from the items they ticked.

import XCTest
@testable import Benah

final class ReceiptTests: XCTestCase {

    // MARK: Reading older Qattahs

    /// Qattahs saved before receipt bills existed have no "extras" or "claims".
    /// They must still load (and not vanish from the list).
    func testOldQattahWithoutNewFieldsStillDecodes() throws {
        let json = """
        {"id":"q1","title":"Dinner","kind":"equal","hostId":"a","participantIds":["a","b"],
         "status":"open","total":4000,"shares":{"a":2000,"b":2000},"paid":{"a":2000},
         "items":[{"id":"1","name":"Grill","unitPrice":3000}]}
        """
        let qattah = try JSONDecoder().decode(Qattah.self, from: Data(json.utf8))
        XCTAssertEqual(qattah.extras, .zero)
        XCTAssertEqual(qattah.claims, [:])
        XCTAssertEqual(qattah.items.first?.quantity, 1)
        XCTAssertEqual(qattah.shares["b"], Money(fils: 2000))
        XCTAssertNil(qattah.lastRemindedAt)
    }

    func testLabelWordsMatchWholeWordsOnly() {
        let parsed = ReceiptParser.parse([
            "Cardamom tea   0.300",
            "Cashew nuts    1.200",
            "Ramadan box    5.000",
            "Strip loin     6.500",
            "Card           13.000",
        ])
        XCTAssertEqual(parsed.items.map(\.name), ["Cardamom tea", "Cashew nuts", "Ramadan box", "Strip loin"])
    }

    // MARK: Reading the receipt text

    func testItemsVatAndTotalAreFound() {
        let parsed = ReceiptParser.parse([
            "SHAWARMA HOUSE",
            "Road 123, Manama  Tel 17123456",
            "12.05.26  20:14",
            "2 x Chicken shawarma      3.000",
            "Karak @ 0.200   0.400",
            "Pepsi  0,500",
            "Subtotal   3.900",
            "VAT 10%    0.390",
            "TOTAL BD   4.290",
            "Cash  5.000",
            "Change  0.710",
        ])
        XCTAssertEqual(parsed.items.map(\.name), ["2 × Chicken shawarma", "Karak", "Pepsi"])
        XCTAssertEqual(parsed.items.map(\.price), [Money(fils: 3000), Money(fils: 400), Money(fils: 500)])
        XCTAssertEqual(parsed.extras, Money(fils: 390))
        XCTAssertEqual(parsed.total, Money(fils: 4290))
    }

    func testRowsWithoutAPriceAreIgnored() {
        XCTAssertNil(ReceiptParser.split("Thank you for visiting"))
        XCTAssertNil(ReceiptParser.split("Date 12.05.26"))
        XCTAssertEqual(ReceiptParser.split("Fries 1.25 BHD")?.price, Money(fils: 1250))
    }

    func testServiceChargeCountsAsExtra() {
        let parsed = ReceiptParser.parse(["Burger  2.500", "Service charge 5%  0.125"])
        XCTAssertEqual(parsed.items.count, 1)
        XCTAssertEqual(parsed.extras, Money(fils: 125))
        XCTAssertNil(parsed.total)
    }

    func testRowsAtTheSameHeightBecomeOneRow() {
        let rows = ReceiptScanner.group([
            .init(text: "3.000", box: CGRect(x: 0.8, y: 0.70, width: 0.1, height: 0.02)),
            .init(text: "Shawarma", box: CGRect(x: 0.1, y: 0.701, width: 0.3, height: 0.02)),
            .init(text: "TOTAL 3.000", box: CGRect(x: 0.1, y: 0.50, width: 0.8, height: 0.02)),
        ])
        XCTAssertEqual(rows, ["Shawarma  3.000", "TOTAL 3.000"])
    }

    // MARK: Shares from ticks

    private func receipt(claims: [String: [String]], extras: Int = 0) -> Qattah {
        var qattah = Qattah(id: "q", title: "Dinner", kind: .itemised, hostId: "h", participantIds: ["h", "a", "b"])
        qattah.items = [
            ReceiptItem(id: "1", name: "Grill", unitPrice: Money(fils: 3000)),
            ReceiptItem(id: "2", name: "Juice", unitPrice: Money(fils: 1000)),
            ReceiptItem(id: "3", name: "Salad", unitPrice: Money(fils: 1500)),
        ]
        qattah.extras = Money(fils: extras)
        qattah.total = qattah.itemsTotal + qattah.extras
        qattah.claims = claims
        return qattah
    }

    func testSharedItemIsSplitAndVatIsProportional() {
        let qattah = receipt(claims: ["h": ["1"], "a": ["2", "3"], "b": ["3"]], extras: 550)
        let shares = qattah.itemisedShares()
        // Items: h 3.000, a 1.000 + 0.750, b 0.750 → VAT 0.550 in the same proportion.
        XCTAssertEqual(shares["h"], Money(fils: 3300))
        XCTAssertEqual(shares["a"], Money(fils: 1925))
        XCTAssertEqual(shares["b"], Money(fils: 825))
        XCTAssertEqual(shares.values.reduce(.zero, +), qattah.total)
    }

    func testItemsNobodyTickedAreSharedByEveryone() {
        let qattah = receipt(claims: ["a": ["2"]])
        let shares = qattah.itemisedShares()
        // Nobody ticked the grill (3.000) or salad (1.500): split three ways. The juice is a's.
        XCTAssertEqual(shares["a"], Money(fils: 1000 + 1000 + 500))
        XCTAssertEqual(shares["h"], Money(fils: 1000 + 500))
        XCTAssertEqual(shares["b"], Money(fils: 1000 + 500))
        XCTAssertEqual(shares.values.reduce(.zero, +), qattah.total)
        XCTAssertEqual(qattah.unpickedItems.map(\.id), ["1", "3"])
    }

    func testEstimateLeavesOutUntickedItems() {
        let qattah = receipt(claims: ["a": ["2"]])
        XCTAssertEqual(qattah.itemisedShares(includeUnpicked: false)["a"], Money(fils: 1000))
        XCTAssertEqual(qattah.itemisedShares(includeUnpicked: false)["b"], .zero)
    }

    func testSharesAlwaysAddUpExactly() {
        let qattah = receipt(claims: ["h": ["1", "2"], "a": ["2", "3"], "b": ["1", "3"]], extras: 777)
        XCTAssertEqual(qattah.itemisedShares().values.reduce(.zero, +), qattah.total)
    }
}
