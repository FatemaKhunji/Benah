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
        XCTAssertEqual(qattah.discount, .zero)
        XCTAssertEqual(qattah.picks, [:])
        XCTAssertEqual(qattah.items.first?.lineTotal, Money(fils: 3000))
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
        XCTAssertEqual(parsed.items.map(\.name), ["Chicken shawarma", "Karak", "Pepsi"])
        XCTAssertEqual(parsed.items.map(\.total), [Money(fils: 3000), Money(fils: 400), Money(fils: 500)])
        XCTAssertEqual(parsed.items.map(\.quantity), [2, 2, 1])
        XCTAssertEqual(parsed.items.map(\.unitPrice), [Money(fils: 1500), Money(fils: 200), Money(fils: 500)])
        XCTAssertEqual(parsed.vat, Money(fils: 390))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertFalse(parsed.vatUncertain)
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
        XCTAssertEqual(parsed.service, Money(fils: 125))
        XCTAssertNil(parsed.total)
    }

    func testRowsAtTheSameHeightBecomeOneRow() {
        let rows = ReceiptRows.group([
            .init(text: "3.000", box: CGRect(x: 0.8, y: 0.70, width: 0.1, height: 0.02)),
            .init(text: "Shawarma", box: CGRect(x: 0.1, y: 0.701, width: 0.3, height: 0.02)),
            .init(text: "TOTAL 3.000", box: CGRect(x: 0.1, y: 0.50, width: 0.8, height: 0.02)),
        ])
        XCTAssertEqual(rows, ["Shawarma  3.000", "TOTAL 3.000"])
    }

    // MARK: Discounts

    func testDiscountIsReadAndTheDiscountedTotalWins() {
        // The case from the review: subtotal 12, total 10 after the discount, 20 paid in cash.
        let parsed = ReceiptParser.parse([
            "Mixed grill  8.000", "Hummus  4.000",
            "Subtotal  12.000", "Discount  -2.000", "Total  10.000", "Cash  20.000", "Change  10.000",
        ])
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.discount, Money(fils: 2000))
        XCTAssertEqual(parsed.total, Money(fils: 10000))
    }

    func testDiscountPrintedInOtherWays() {
        for row in ["Discount 10%  (1.000)", "Less discount  1.000-", "Promo  -1.000", "خصم  ١٫٠٠٠", "Coupon BD 1.000"] {
            let parsed = ReceiptParser.parse(["Pizza  10.000", row, "Total  9.000"])
            XCTAssertEqual(parsed.discount, Money(fils: 1000), row)
            XCTAssertEqual(parsed.items.count, 1, row)
            XCTAssertEqual(parsed.total, Money(fils: 9000), row)
        }
    }

    func testDiscountAlreadyInTheItemPricesIsNotTakenTwice() {
        let parsed = ReceiptParser.parse(["Shirt  6.000", "Socks  2.000", "Total discount  2.000", "Total  8.000"])
        XCTAssertEqual(parsed.discount, .zero)
        XCTAssertEqual(parsed.total, Money(fils: 8000))
    }

    func testTotalBeforeTheDiscountIsNotTheTotal() {
        let parsed = ReceiptParser.parse(["Shirt  10.000", "Total  10.000", "Discount  2.000", "Net total  8.000"])
        XCTAssertEqual(parsed.discount, Money(fils: 2000))
        XCTAssertEqual(parsed.total, Money(fils: 8000))
        let other = ReceiptParser.parse(["Shirt  10.000", "Total  10.000", "Discount  2.000", "Total after discount  8.000"])
        XCTAssertEqual(other.discount, Money(fils: 2000))
        XCTAssertEqual(other.total, Money(fils: 8000))
    }

    // MARK: The right total

    func testCashIsNeverTheTotal() {
        let parsed = ReceiptParser.parse(["Burger  2.500", "Total  2.500", "Total paid  20.000", "Cash  20.000"])
        XCTAssertEqual(parsed.total, Money(fils: 2500))
    }

    func testTheTotalThatAgreesWithTheItemsWins() {
        // "Total" twice: the sums say which one is right.
        let parsed = ReceiptParser.parse(["Burger  2.500", "Fries  1.000", "Total  3.500", "Total  35.000"])
        XCTAssertEqual(parsed.total, Money(fils: 3500))
    }

    func testThousands() {
        let parsed = ReceiptParser.parse(["Catering  1,234.500", "Total  1,234.500"])
        XCTAssertEqual(parsed.items.first?.total, Money(fils: 1_234_500))
        XCTAssertEqual(parsed.total, Money(fils: 1_234_500))
    }

    // MARK: VAT

    func testVatAlreadyInThePricesIsNotAddedAgain() {
        // 11.000 is the sum of the items: the 1.000 of VAT is inside it.
        let parsed = ReceiptParser.parse(["Grill  7.700", "Juice  3.300", "VAT 10%  1.000", "Total  11.000"])
        XCTAssertEqual(parsed.vat, Money(fils: 1000))
        XCTAssertTrue(parsed.vatIncluded)
        XCTAssertFalse(parsed.vatUncertain)
    }

    func testVatIncludedInWordsWithoutATotal() {
        XCTAssertTrue(ReceiptParser.parse(["Grill  11.000", "Incl. VAT 10%  1.000"]).vatIncluded)
    }

    func testVatThatCannotBeCheckedIsFlagged() {
        XCTAssertTrue(ReceiptParser.parse(["Grill  11.000", "VAT 10%  1.000"]).vatUncertain)
    }

    func testVatPrintedTwiceCountsOnce() {
        let parsed = ReceiptParser.parse([
            "Grill  10.000", "Total excl. VAT  10.000", "VAT 10%  1.000", "Total incl. VAT  11.000",
            "Tax summary", "VAT 10%  1.000", "10%  10.000",
        ])
        XCTAssertEqual(parsed.vat, Money(fils: 1000))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 11000))
        XCTAssertEqual(parsed.items.count, 1)
    }

    func testVatServiceAndDiscountTogether() {
        let parsed = ReceiptParser.parse([
            "Grill  10.000", "Discount  1.000", "Service 10%  0.900", "VAT 10%  0.990", "Net amount  10.890",
        ])
        XCTAssertEqual(parsed.total, Money(fils: 10890))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.service, Money(fils: 900))
    }

    // MARK: Quantities

    private func line(_ row: String, header: String? = nil) -> ParsedReceipt.Line? {
        ReceiptParser.parse([header, row].compactMap { $0 }).items.first
    }

    func testQuantityUnitPriceAndLineTotalAreSeparate() {
        let expected = ParsedReceipt.Line(name: "Shawarma", quantity: 2, unitPrice: Money(fils: 1500), total: Money(fils: 3000))
        for row in ["2 x Shawarma  3.000", "2 Shawarma  3.000", "Shawarma x2  3.000", "Shawarma 2 x 1.500  3.000",
                    "Shawarma 2 1.500 3.000", "Shawarma 1.500 2 3.000", "Shawarma @ 1.500  3.000", "2x Shawarma 1.500 3.000"] {
            XCTAssertEqual(line(row), expected, row)
        }
        XCTAssertEqual(line("Shawarma 2  3.000", header: "Item  Qty  Amount"), expected)
    }

    func testNumbersInNamesAreNotQuantities() {
        XCTAssertEqual(line("7 Up  0.300")?.name, "7 Up")
        XCTAssertEqual(line("7 Up  0.300")?.quantity, 1)
        XCTAssertEqual(line("Combo 3  2.500"), .init(name: "Combo 3", quantity: 1, unitPrice: Money(fils: 2500), total: Money(fils: 2500)))
        XCTAssertEqual(line("Pepsi 330 2 0.300 0.600"), .init(name: "Pepsi 330", quantity: 2, unitPrice: Money(fils: 300), total: Money(fils: 600)))
    }

    func testThreeForOneDinarKeepsThePrintedTotal() {
        let item = line("Croissant 3 x 0.333  1.000")
        XCTAssertEqual(item, .init(name: "Croissant", quantity: 3, unitPrice: Money(fils: 333), total: Money(fils: 1000)))
        let saved = ReceiptItem(id: "1", name: "Croissant", unitPrice: Money(fils: 333), quantity: 3, total: Money(fils: 1000))
        XCTAssertEqual(saved.lineTotal, Money(fils: 1000))
    }

    func testNameOnTheRowAbove() {
        let parsed = ReceiptParser.parse(["Qty  Description  Amount", "Chicken biryani", "2 x 1.500  3.000", "Total  3.000"])
        XCTAssertEqual(parsed.items, [.init(name: "Chicken biryani", quantity: 2, unitPrice: Money(fils: 1500), total: Money(fils: 3000))])
    }

    // MARK: Arabic and bilingual receipts

    private func block(_ text: String, x: CGFloat, y: CGFloat) -> ReceiptRows.Block {
        .init(text: text, box: CGRect(x: x, y: y, width: 0.1, height: 0.02))
    }

    func testArabicReceiptIsReadFromTheRight() {
        let rows = ReceiptRows.group([
            // المبلغ | السعر | الكمية | الصنف (amount on the left, name on the right)
            block("٣٫٠٠٠", x: 0.05, y: 0.8), block("١٫٥٠٠", x: 0.3, y: 0.8), block("٢", x: 0.5, y: 0.8), block("شاورما", x: 0.8, y: 0.8),
            block("0.500", x: 0.05, y: 0.7), block("ماء", x: 0.8, y: 0.7),
            block("0.350", x: 0.05, y: 0.6), block("ضريبة القيمة المضافة", x: 0.7, y: 0.6),
            block("3.850", x: 0.05, y: 0.5), block("الإجمالي", x: 0.8, y: 0.5),
            block("5.000", x: 0.05, y: 0.4), block("نقدا", x: 0.8, y: 0.4),
        ])
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.items, [
            .init(name: "شاورما", quantity: 2, unitPrice: Money(fils: 1500), total: Money(fils: 3000)),
            .init(name: "ماء", quantity: 1, unitPrice: Money(fils: 500), total: Money(fils: 500)),
        ])
        XCTAssertEqual(parsed.vat, Money(fils: 350))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 3850))
    }

    func testArabicRowReadAsOneBlock() {
        XCTAssertEqual(line("3.000 1.500 2 شاورما"),
                       .init(name: "شاورما", quantity: 2, unitPrice: Money(fils: 1500), total: Money(fils: 3000)))
    }

    func testBilingualRowKeepsBothNames() {
        let rows = ReceiptRows.group([
            block("Chicken", x: 0.05, y: 0.8), block("دجاج", x: 0.4, y: 0.8), block("2.000", x: 0.85, y: 0.8),
            block("Total", x: 0.05, y: 0.7), block("المجموع", x: 0.4, y: 0.7), block("2.000", x: 0.85, y: 0.7),
        ])
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.items.map(\.name), ["Chicken دجاج"])
        XCTAssertEqual(parsed.total, Money(fils: 2000))
    }

    func testBilingualRowsWithThePriceInTheMiddle() {
        let rows = ReceiptRows.group([
            block("Chicken", x: 0.05, y: 0.8), block("2.000", x: 0.45, y: 0.8), block("دجاج", x: 0.8, y: 0.8),
            block("Shawarma", x: 0.05, y: 0.75), block("2", x: 0.3, y: 0.75), block("1.500", x: 0.4, y: 0.75),
            block("3.000", x: 0.55, y: 0.75), block("شاورما", x: 0.8, y: 0.75),
            block("VAT 10%", x: 0.05, y: 0.7), block("0.500", x: 0.45, y: 0.7), block("ضريبة 10%", x: 0.8, y: 0.7),
            block("Total", x: 0.05, y: 0.6), block("5.500", x: 0.45, y: 0.6), block("الإجمالي", x: 0.8, y: 0.6),
            block("Cash", x: 0.05, y: 0.5), block("10.000", x: 0.45, y: 0.5), block("نقدا", x: 0.8, y: 0.5),
        ])
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.items, [
            .init(name: "Chicken دجاج", quantity: 1, unitPrice: Money(fils: 2000), total: Money(fils: 2000)),
            .init(name: "Shawarma شاورما", quantity: 2, unitPrice: Money(fils: 1500), total: Money(fils: 3000)),
        ])
        XCTAssertEqual(parsed.vat, Money(fils: 500))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 5500))
    }

    func testPriceInTheMiddleReadAsOneBlock() {
        XCTAssertEqual(ReceiptParser.parse(["Tea  0.500", "Total 0.500 الإجمالي"]).total, Money(fils: 500))
        XCTAssertNil(ReceiptParser.split("Save 1.000 today"))
        XCTAssertNil(ReceiptParser.split("1.500 each"))
    }

    // MARK: Words and numbers that look like something else

    func testQuantityColumnBeforeTheNames() {
        let header = "Qty  Description  Amount"
        XCTAssertEqual(line("1 Pepsi 330  0.300", header: header),
                       .init(name: "Pepsi 330", quantity: 1, unitPrice: Money(fils: 300), total: Money(fils: 300)))
        XCTAssertEqual(line("2 Combo 3  5.000", header: header),
                       .init(name: "Combo 3", quantity: 2, unitPrice: Money(fils: 2500), total: Money(fils: 5000)))
        XCTAssertEqual(line("Pepsi 330  0.300", header: "Item  Qty  Amount")?.quantity, 1)
    }

    func testLessSugarIsNotADiscount() {
        let parsed = ReceiptParser.parse(["Karak less sugar  0.300", "Total  0.300"])
        XCTAssertEqual(parsed.items.map(\.name), ["Karak less sugar"])
        XCTAssertEqual(parsed.discount, .zero)
    }

    // MARK: Two real receipts

    /// A block where it is on the photo: left, top and height in pixels of a 1500 × 2000 copy.
    private func at(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = 30) -> ReceiptRows.Block {
        .init(text: text, box: CGRect(x: x / 1500, y: 1 - (y + height / 2) / 2000, width: width / 1500, height: height / 2000))
    }

    func testDeliveryReceiptWithPricesOnTwoLines() {
        let rows = ReceiptRows.group([
            at("talabat #7937", 660, 110, 300, 40), at("26.12.2026 03:17", 680, 220, 270), at("2 Items", 775, 662, 115),
            at("1 x", 645, 745, 40), at("Angus", 702, 750, 110), at("BHD3.", 952, 740, 85, 25), at("900", 988, 766, 48, 25),
            at("Pepperoni", 702, 787, 180), at("Pizza", 706, 824, 90), at("Burger", 706, 861, 120),
            at("1 x Without", 710, 908, 170), at("Vegetable", 710, 938, 150), at("--", 1032, 925, 20),
            at("1 x Single Patty", 715, 988, 230), at("--", 1040, 990, 20),
            at("1 x Without Pickles", 718, 1035, 285), at("1 x Not Spicy", 728, 1165, 210),
            at("1 x Chicken", 732, 1218, 185), at("BHD1", 1032, 1218, 65, 25), at(".000", 1052, 1246, 52, 25),
            at("Strips (2 Pcs)", 732, 1250, 212),
            at("1 x", 672, 1303, 40), at("Homemad", 737, 1310, 200), at("BHD0.", 1015, 1308, 90, 25), at("400", 1052, 1340, 55, 25),
            at("e Burger", 737, 1352, 170), at("Sauce", 740, 1394, 115),
            at("** No cutlery.", 770, 1472, 240),
            at("Subtotal", 682, 1567, 130), at("BHD5.", 1008, 1552, 98, 28), at("300", 1048, 1592, 60, 28),
            at("Service Fee", 684, 1636, 148), at("BHD0.", 1025, 1628, 85, 25), at("160", 1062, 1659, 50, 25),
            at("Discount", 684, 1702, 115), at("BHD2", 1028, 1694, 75, 25), at("000", 1060, 1722, 50, 25),
            at("Total", 685, 1797, 118, 45), at("BHD3.", 1000, 1782, 106, 30), at("460", 1045, 1825, 68, 30),
            at("VAT (Incl.)", 686, 1878, 130), at("--", 1095, 1883, 18),
        ])
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.items.map(\.name), ["Angus Pepperoni Pizza Burger", "Chicken Strips (2 Pcs)", "Homemad e Burger Sauce"])
        XCTAssertEqual(parsed.items.map(\.total), [Money(fils: 3900), Money(fils: 1000), Money(fils: 400)])
        XCTAssertEqual(parsed.service, Money(fils: 160))
        XCTAssertEqual(parsed.discount, Money(fils: 2000))
        XCTAssertEqual(parsed.total, Money(fils: 3460))
        XCTAssertEqual(parsed.vat, .zero)
    }

    /// The seven lines of the market receipt: (number and name, barcode, quantity, price, amount).
    private let market: [(name: String, code: String, qty: Int, price: Int, total: Int)] = [
        ("1  HARIBO MEGA ROULETTE 45GM", "8691216097056", 1, 300, 300),
        ("2  FONZIES BIG RING CHEESE SNACK 60G", "9556072140058", 2, 500, 1000),
        ("3  SKY CHIPS 22GM", "9501100015587", 1, 125, 125),
        ("4  OKAY CHIPS SALTED 30GM", "2010100142294", 4, 200, 800),
        ("5  TT PEACH ICE TEA 330ML", "6254000157231", 1, 300, 300),
        ("6  AWAL STAR CHEESE CHIPS", "6084001191336", 3, 100, 300),
        ("7  SUPER BLUEBERRY DRINK", "6251897001135", 2, 300, 600),
    ]

    private enum AmountRow { case barcode, name, own, after }

    private func checkMarket(_ place: AmountRow, file: StaticString = #filePath, line: UInt = #line) {
        var rows = ["CR No : 50532 -14", "Mob No : 33164567", "SL  Commodity  Qty  Price  Amt",
                    "لا  اسم العنصر  الكمية  السعر  إجمالي"]
        for item in market {
            let amount = Money(fils: item.total).plainText
            let numbers = "\(item.code)  \(item.qty).00  \(Money(fils: item.price).plainText)"
            switch place {
            case .barcode: rows += [item.name, numbers + "  " + amount]
            case .name: rows += [item.name + "  " + amount, numbers]
            case .own: rows += [item.name, amount, numbers]
            case .after: rows += [item.name, numbers, amount]
            }
        }
        rows += ["Total Qty :  14.00", "Total Amount / المبلغ الإجمالي :  3.425", "Net Amount / كمية الشبكة  3.425",
                 "Pay By Card / الدفع عن طريق البطاقة  3.425", "Pay By BenefitPay /  0.000", "Balance/ توازن :  0.000"]
        let parsed = ReceiptParser.parse(rows)
        XCTAssertEqual(parsed.items.map(\.name), market.map { String($0.name.dropFirst(3)) }, file: file, line: line)
        XCTAssertEqual(parsed.items.map(\.quantity), market.map(\.qty), file: file, line: line)
        XCTAssertEqual(parsed.items.map(\.unitPrice.fils), market.map(\.price), file: file, line: line)
        XCTAssertEqual(parsed.items.map(\.total.fils), market.map(\.total), file: file, line: line)
        XCTAssertEqual(parsed.total, Money(fils: 3425), file: file, line: line)
        XCTAssertEqual(parsed.discount, .zero, file: file, line: line)
    }

    func testMarketReceiptWithTheAmountOnTheBarcodeRow() { checkMarket(.barcode) }
    /// The photo is a little tilted, so the amount can land on the name's row instead.
    func testMarketReceiptWithTheAmountOnTheNameRow() { checkMarket(.name) }
    func testMarketReceiptWithTheAmountOnItsOwnRow() { checkMarket(.own) }
    func testMarketReceiptWithTheAmountUnderTheNumbers() { checkMarket(.after) }

    /// Seen on a real scan: "1.00" was read as "100" and ended up in the name.
    func testQuantityReadWithoutItsDot() {
        let header = "SL  Commodity  Qty  Price  Amt"
        XCTAssertEqual(ReceiptParser.parse([header, "1  HARIBO MEGA ROULETTE 45GM  100  0.300", "8691216097056  0.300"]).items,
                       [.init(name: "HARIBO MEGA ROULETTE 45GM", quantity: 1, unitPrice: Money(fils: 300), total: Money(fils: 300))])
        XCTAssertEqual(line("CHIPS  400  0.200  0.800", header: header),
                       .init(name: "CHIPS", quantity: 4, unitPrice: Money(fils: 200), total: Money(fils: 800)))
        XCTAssertEqual(line("Pepsi 300  0.300", header: header)?.name, "Pepsi 300")
    }

    func testNetAmountWinsOverTheTotalBeforeIt() {
        let parsed = ReceiptParser.parse(["Rice  4.000", "Total Amount  4.000", "Discount  0.500",
                                          "Net Amount / كمية الشبكة  3.500"])
        XCTAssertEqual(parsed.total, Money(fils: 3500))
    }

    func testPricesReadSlightlyWrong() {
        XCTAssertEqual(ReceiptParser.split("Sauce  BHDO.400")?.price, Money(fils: 400))
        XCTAssertEqual(ReceiptParser.split("Chips  0 800")?.price, Money(fils: 800))
        let rows = ReceiptRows.group([at("Service Fee", 684, 1636, 148), at("BHDO.", 1025, 1628, 85, 25), at("160", 1062, 1659, 50, 25)])
        XCTAssertEqual(ReceiptParser.parse(rows).service, Money(fils: 160))
    }

    // MARK: Other currencies and right-to-left tables (from a set of Egyptian receipts)

    /// Rows as they are on the paper, pieces from left to right.
    private func scanned(_ rows: [[String]], slope: Double = 0) -> ParsedReceipt {
        var blocks: [ReceiptRows.Block] = []
        for (row, pieces) in rows.enumerated() {
            for (column, text) in pieces.enumerated() {
                let x = Double(column) / Double(pieces.count), width = 0.8 / Double(pieces.count)
                let y = 0.9 - Double(row) * 0.03 + slope * (x + width / 2)
                blocks.append(.init(text: text, box: CGRect(x: x, y: y, width: width, height: 0.02), slope: slope))
            }
        }
        return ReceiptParser.parse(ReceiptRows.group(blocks))
    }

    func testCurrencyNextToThePrice() {
        let receipt = scanned([["Deli Latte", "1", "LE. 45.00"], ["Parking ticket", "20,00 LE"], ["Total", "EGP 65.00 EGP"]])
        XCTAssertEqual(receipt.items.map(\.total.fils), [45_000, 20_000])
        XCTAssertEqual(receipt.total, Money(fils: 65_000))
        XCTAssertTrue(receipt.addsUp)
    }

    func testWholeAmountsOnlyWhenTheyAddUp() {
        let receipt = scanned([["Bill Number :18047"], ["Table :112", "Payment :Cash"], ["Description", "Qty", "Price", "Total"],
                               ["Nestle Small", "1", "11", "11"], ["Single Turkish", "2", "24", "48"],
                               ["Service (%)", "12", "7.08"], ["Net Total", "66.08"]])
        XCTAssertEqual(receipt.items.map(\.name), ["Nestle Small", "Single Turkish"])
        XCTAssertEqual(receipt.items.map(\.quantity), [1, 2])
        XCTAssertEqual(receipt.items.map(\.total.fils), [11_000, 48_000])
        XCTAssertTrue(receipt.addsUp)
    }

    func testRightToLeftTableInEgyptianSpelling() {
        let receipt = scanned([["26754", "فاتورة مبيعات رقم"], ["إجمالى", "السعر", "الكمية", "الصنف"],
                               ["248", "62", "4", "حمالة قطن"], ["165", "55", "3", "بوكسر"],
                               ["7", "عدد القطع المباعة"], ["413", "إجمالى المبلغ المطلوب"]])
        XCTAssertEqual(receipt.items.map(\.name), ["حمالة قطن", "بوكسر"])
        XCTAssertEqual(receipt.items.map(\.quantity), [4, 3])
        XCTAssertEqual(receipt.total, Money(fils: 413_000))
        XCTAssertTrue(receipt.addsUp)
    }

    func testSoldByWeightIsOnePiece() {
        let receipt = scanned([["قيمة", "كمية", "سعر", "إسم"], ["٣١,٠٣", "٠,٥٣٥", "٥٨,٠٠", "مش لبنانى"],
                               ["١٠,٠٠", "٢,٠٠٠", "٥,٠٠", "شيبسى"], ["٤١,٠٣", "المطلوب"]])
        XCTAssertEqual(receipt.items.map(\.quantity), [1, 2])
        XCTAssertEqual(receipt.items.map(\.total.fils), [31_030, 10_000])
        XCTAssertTrue(receipt.addsUp)
    }

    func testTwoFactsOnOneRow() {
        let receipt = scanned([["الاجمالى", "العدد", "الصنف"], ["21.00", "6", "فانون لايت"], ["6.00", "2", "شيبسي جبنه"],
                               ["27.00", "الاجمالى", "2", "عدد الاصناف"], ["23.00", "المتبقى", "50.00", "المدفوع"]])
        XCTAssertEqual(receipt.items.count, 2)
        XCTAssertEqual(receipt.total, Money(fils: 27_000))
    }

    func testTotalOnTheRowUnderItsWord() {
        let receipt = scanned([["1.000", "Mineral Water", "12.950", "12.950"], ["2.000", "Coffee", "10.000", "20.000"],
                               ["Sub Total", "32.950"], ["FINAL TOTAL"], ["32.950"]])
        XCTAssertEqual(receipt.items.map(\.quantity), [1, 2])
        XCTAssertEqual(receipt.items.map(\.name), ["Mineral Water", "Coffee"])
        XCTAssertEqual(receipt.total, Money(fils: 32_950))
    }

    func testTiltedPhotoKeepsNamesWithTheirPrices() {
        let rows = [["Tea", "0.500"], ["Coffee", "1.200"], ["Cake", "2.000"], ["Total", "3.700"]]
        let receipt = scanned(rows, slope: 0.08)
        XCTAssertEqual(receipt.items.map(\.name), ["Tea", "Coffee", "Cake"])
        XCTAssertEqual(receipt.items.map(\.total.fils), [500, 1200, 2000])
        XCTAssertTrue(receipt.addsUp)
    }

    // MARK: Three more real receipts (photos, not scans)

    /// The name is on four rows, with the price beside the second one and "1 PCS x 1.727" at the end.
    private var phoneShop: [ReceiptRows.Block] {
        [at("Anwar Al Bahrain Phones", 616, 791, 195), at("33557505 . CR:84624", 635, 951, 163), at("http://4anwar.net", 651, 1030, 134),
         at("Served by: Anwar Malkiya Shop, CR:84624-11", 543, 1085, 352), at("POS: Anwar Malkiya Shop 1", 612, 1111, 215),
         at("Remax Car Charger USB-", 508, 1181, 258), at("A+Type-C Output Car", 508, 1210, 227), at("1.727 BD", 832, 1218, 108),
         at("Charger 30W PD+QC", 508, 1242, 223), at("RCC359 (1 Year Warranty)", 508, 1271, 269), at("1 PCS x 1.727 BD", 577, 1298, 133, 24),
         at("Remax 58.5w Dual Port", 507, 1345, 246), at("Faster Charging RCC215", 507, 1377, 257), at("2.636 BD", 838, 1368, 108),
         at("(One Year Warranty)", 507, 1409, 214), at("1 PCS x 2.636 BD", 578, 1433, 135, 24),
         at("-----", 886, 1502, 64, 10), at("Subtotal", 505, 1547, 92), at("4.363 BD", 843, 1541, 112),
         at("Tax 10%", 505, 1587, 89), at("0.437 BD", 844, 1580, 113), at("-----", 890, 1619, 66, 10),
         at("Total", 505, 1665, 57), at("4.800 BD", 847, 1660, 113), at("Card", 504, 1713, 52), at("4.800 BD", 848, 1707, 114),
         at("Customer: 34439910", 640, 1772, 187), at("Order 26110-40-003852", 632, 1896, 208), at("12/21/2026, 12:55 PM", 642, 1926, 189)]
    }

    func testNameOnFourRowsWithThePriceBesideTheSecond() {
        let parsed = ReceiptParser.parse(ReceiptRows.groupWithGaps(phoneShop))
        XCTAssertEqual(parsed.items.map(\.name), ["Remax Car Charger USB-A+Type-C Output Car Charger 30W PD+QC RCC359 (1 Year Warranty)",
                                                  "Remax 58.5w Dual Port Faster Charging RCC215 (One Year Warranty)"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 1])
        XCTAssertEqual(parsed.items.map(\.total.fils), [1727, 2636])
        XCTAssertEqual(parsed.vat, Money(fils: 437))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 4800))
        XCTAssertTrue(parsed.addsUp)
    }

    /// "Food" and "Beverage" sum up the items above them, and a name goes on under its quantity.
    func testSumsOfFoodAndBeverageAreNotItems() {
        let parsed = ReceiptParser.parse(ReceiptRows.groupWithGaps([
            at("VAT REG # 220024049700002", 208, 492, 290, 22), at("*****VAT INVOICE*****", 230, 522, 243, 22),
            at("28 JOY", 125, 575, 68, 22), at("Trans: 6481", 125, 605, 125, 22), at("WS#: 4", 517, 613, 71, 22),
            at("CHK 4337", 123, 661, 92, 22), at("TBL 63/1", 297, 665, 90, 22), at("GST 4", 527, 671, 59, 22), at("12/29/2026 10:37 PM", 239, 695, 217, 22),
            at("Dine In", 258, 751, 160, 24),
            at("1 MUSHROOM SOUP", 133, 777, 172, 22), at("3.364", 453, 783, 58, 22), at("1 CRISPY CHICKEN CAESAR", 133, 805, 262, 22), at("5.636", 452, 811, 58, 22),
            at("1 ROASTED TOMATO &", 133, 833, 203, 22), at("MASCARPONE PENNE", 153, 862, 182, 22), at("6.545", 450, 868, 58, 22),
            at("1 STILL WATER 250ML", 132, 890, 212, 22), at("1.727", 451, 896, 56, 22),
            at("Food", 150, 944, 46, 22), at("BD15.545", 413, 951, 93, 22), at("Beverage", 149, 973, 92, 22), at("BD1.727", 424, 979, 81, 22),
            at("VAT 10%", 149, 1000, 80, 22), at("BD1.727", 423, 1007, 81, 22), at("Total Due", 117, 1029, 199, 26), at("BD18.999", 387, 1037, 183, 26),
        ]))
        XCTAssertEqual(parsed.items.map(\.name), ["MUSHROOM SOUP", "CRISPY CHICKEN CAESAR", "ROASTED TOMATO & MASCARPONE PENNE", "STILL WATER 250ML"])
        XCTAssertEqual(parsed.items.map(\.total.fils), [3364, 5636, 6545, 1727])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 1, 1, 1])
        XCTAssertEqual(parsed.vat, Money(fils: 1727))
        XCTAssertFalse(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 18_999))
        XCTAssertTrue(parsed.addsUp)
    }

    /// A choice printed close under its item, VAT on top, and "Total Exclusive-Taxed items" under the total.
    private func shawarma(rounding: String?) -> ParsedReceipt {
        ReceiptParser.parse(ReceiptRows.groupWithGaps([
            at("Bushish Shawarma", 523, 793, 366, 50), at("44139-8", 666, 917, 82), at("Order 240217", 419, 943, 144, 45), at("Pick up", 902, 948, 84, 45),
            at("Server nelson", 417, 982, 158), at("Terminal 5", 869, 984, 117), at("30/12/2026", 415, 1010, 121), at("22:14", 927, 1012, 60),
            at("2 Chicken Sandwich (T)", 410, 1072, 269, 36), at("1.400", 929, 1071, 59), at("Lebnanes Bread", 534, 1106, 170, 46),
            at("1 Jumbo Falafel (T)", 408, 1131, 233, 36), at("0.540", 926, 1132, 62), at("cut", 531, 1163, 36),
            at("SubTotal", 401, 1222, 100), at("BD 1.940", 890, 1228, 101), at("VAT 10%", 400, 1254, 90), at("BD 0.194", 891, 1259, 100),
            at("Rounding", 398, 1286, 102)] + (rounding.map { [at($0, 879, 1291, 114)] } ?? []) + [
            at("Total", 398, 1328, 60, 48), at("BD 2.125", 889, 1335, 103, 48),
            at("Total Exclusive-Taxed items: 1.940", 391, 1435, 422), at("Total Non Exclusive Taxed items: 0.000", 389, 1468, 472),
            at("Reference# 69", 609, 1565, 160)]))
    }

    func testVatOnTopIsNotTakenForIncluded() {
        for rounding in ["BD -0.009", "BD 0.009", nil] {
            let parsed = shawarma(rounding: rounding)
            XCTAssertEqual(parsed.items.map(\.name), ["Chicken Sandwich (T)", "Jumbo Falafel (T)"])
            XCTAssertEqual(parsed.items.map(\.quantity), [2, 1])
            XCTAssertEqual(parsed.items.map(\.total.fils), [1400, 540])
            XCTAssertEqual(parsed.vat, Money(fils: 194))
            XCTAssertFalse(parsed.vatIncluded, rounding ?? "not read")
            XCTAssertEqual(parsed.total, Money(fils: 2125), rounding ?? "not read")
            XCTAssertTrue(parsed.addsUp, rounding ?? "not read")
        }
    }

    // MARK: Names on several rows

    func testWrappedNamesAreJoined() {
        func names(_ rows: [String]) -> [String] { ReceiptParser.parse(rows).items.map(\.name) }
        XCTAssertEqual(names(["2 Chicken Machboos with", "extra daqoos   5.000", "1 Tea   0.300", "Total   5.300"]),
                       ["Chicken Machboos with extra daqoos", "Tea"])
        XCTAssertEqual(ReceiptParser.parse(["2 Chicken Machboos with", "extra daqoos   5.000", "Total   5.000"]).items.first?.quantity, 2)
        XCTAssertEqual(names(["Fish & Chips (large) +", "Tartar sauce   3.500", "Total   3.500"]), ["Fish & Chips (large) + Tartar sauce"])
    }

    /// Headings, tables, waiters and notes stay out of the names.
    func testOtherWordsAreNotJoinedToNames() {
        func names(_ rows: [String]) -> [String] { ReceiptParser.parse(rows).items.map(\.name) }
        XCTAssertEqual(names(["28 JOY", "Latte   1.500", "Total   1.500"]), ["Latte"])
        XCTAssertEqual(names(["Hot drinks", "Karak   0.300", "Cold drinks", "Pepsi   0.400", "Total   0.700"]), ["Karak", "Pepsi"])
        XCTAssertEqual(names(["2 Burger   3.000", "no onions", "1 Fries   0.800", "Total   3.800"]), ["Burger", "Fries"])
        XCTAssertEqual(names(["-INVOICE-", "Chopping board", "1 x 1.900   1.900", "Total   1.900"]), ["Chopping board"])
    }

    /// Two items that cost the same, each with its own "1 PCS x" row and nothing beside the name.
    func testItemsWithTheSamePriceStaySeparate() {
        let parsed = ReceiptParser.parse(["Tea", "1 PCS x 0.500 BD", "Coffee", "1 PCS x 0.500 BD", "Total   1.000"])
        XCTAssertEqual(parsed.items.map(\.name), ["Tea", "Coffee"])
        XCTAssertTrue(parsed.addsUp)
        let both = ReceiptParser.parse(["Tea   0.500", "1 PCS x 0.500 BD", "Coffee   0.500", "1 PCS x 0.500 BD", "Total   1.000"])
        XCTAssertEqual(both.items.map(\.name), ["Tea", "Coffee"])
    }

    func testQuantityAndWeightUnderTheName() {
        let parsed = ReceiptParser.parse(["Water 1.5L   0.600 BD", "3 Units x 0.200 BD", "Tomato   2.000 BD", "0.500 kg x 4.000 BD", "Total   2.600 BD"])
        XCTAssertEqual(parsed.items, [.init(name: "Water 1.5L", quantity: 3, unitPrice: Money(fils: 200), total: Money(fils: 600)),
                                      .init(name: "Tomato", quantity: 1, unitPrice: Money(fils: 2000), total: Money(fils: 2000))])
        XCTAssertTrue(parsed.addsUp)
    }

    // MARK: Sums that look like items, and totals under other names (from the SROIE receipts)

    func testFoodAndBeverageAreLeftOutEvenWhenAPriceWasMisread() {
        let parsed = ReceiptParser.parse(["1 Soup   3.364", "1 Salad   5.836", "1 Water   1.727", "Food   9.000", "Beverage   1.727",
                                          "VAT 10%   1.073", "Total Due   11.800"])
        XCTAssertEqual(parsed.items.map(\.name), ["Soup", "Salad", "Water"])
        XCTAssertFalse(parsed.addsUp)
        XCTAssertEqual(parsed.total, Money(fils: 11_800))
    }

    func testTheTotalAfterRoundingWins() {
        for (rounding, total) in [("-0.02", "41.50"), ("0.02", "41.50"), ("0.02-", "41.50"), ("0.03", "41.55")] {
            let parsed = ReceiptParser.parse(["Green tea   2.00", "Shiro ramen   33.60", "Total (excluding GST) :   35.60", "Serv. charge (10%) :   3.56",
                                              "GST payable :   2.36", "Total (inclusive of GST) :   41.52", "Rounding adj :   \(rounding)",
                                              "Total :   \(total)", "Cash   50.00", "Change due   8.50"])
            XCTAssertEqual(parsed.total?.plainText, total + "0", rounding)
            XCTAssertEqual(parsed.vat, Money(fils: 2360))
            XCTAssertFalse(parsed.vatIncluded)
            XCTAssertTrue(parsed.addsUp, rounding)
        }
    }

    func testTotalFromWhatWasPaidLessTheChange() {
        let parsed = ReceiptParser.parse(["Noodles   3.200", "Juice   1.100", "Subtotal   4.300", "Cash   10.000", "Change   5.700", "VAT 10%   0.391"])
        XCTAssertEqual(parsed.total, Money(fils: 4300))
        XCTAssertTrue(parsed.vatIncluded)
        XCTAssertTrue(parsed.addsUp)
    }

    func testItemsAreNeverTakenForFees() {
        let parsed = ReceiptParser.parse(["1 Ko nabe inaniwa   24.00", "Udon @ 24.00", "1 Green tea @ 1.00   1.00", "1 Gyoza 5pcs @ 15.00   15.00",
                                          "1 Garlic chahan   6.00", "4 Total :   46.00", "Service chg 10% :   4.00", "GST :   3.00", "Net total :   53.00"])
        XCTAssertEqual(parsed.items.map(\.name), ["Ko nabe inaniwa Udon", "Green tea", "Gyoza 5pcs", "Garlic chahan"])
        XCTAssertEqual(parsed.service, Money(fils: 4000))
        XCTAssertEqual(parsed.total, Money(fils: 53_000))
        XCTAssertTrue(parsed.addsUp)
    }

    /// The items agree with a sum in the middle, but another total is printed twice: ask to check.
    func testASumInTheMiddleIsNotTrusted() {
        let parsed = ReceiptParser.parse(["Tower   75.470", "Latte   8.580", "84.050", "Total sales (incl. VAT 10%)   98.000", "Total   98.000"])
        XCTAssertEqual(parsed.total, Money(fils: 98_000))
        XCTAssertFalse(parsed.addsUp)
    }

    func testVatTableUnderTheTotalIsNotTheTotal() {
        let parsed = ReceiptParser.parse(["Glue   11.00", "Total inclusive GST:   11.00", "GST summary", "SR 10%   10.00   1.00   11.00", "Total   20.00   2.00   22.00"])
        XCTAssertEqual(parsed.total, Money(fils: 11_000))
        XCTAssertEqual(parsed.items.count, 1)
    }

    /// A supermarket: barcode, name with amount, then "Line Amt." with quantity, price and amount again.
    func testSupermarketWithALineAmountUnderEachItem() {
        let parsed = scanned([["Tax Invoice"], ["Slip:", "0000101202000122224", "POS:", "101202"], ["Date:", "30/12/26 21:55"],
                              ["Item", "Qty", "Price", "Total"], ["80104230"], ["STRAWBERRY FRES EYGP pac", "0.300"], ["Line Amt.", "2", "0.150", "0.300", "A"],
                              ["6281007035002"], ["2+1 MRAI YGR 150G BT pac", "1.100"], ["Line Amt.", "1", "1.100", "1.100", "B"],
                              ["Total  BHD", "1.400"], ["NBB Online (EFT)", "1.400"], ["5538"], ["Number of Items:", "2"],
                              ["VAT%", "Net.Amt", "VAT", "Amount"], ["A", "10", "0.273", "0.027", "0.300"], ["B", "0", "1.100", "0.000", "1.100"],
                              ["Card:", "MASTER"], ["Amount: BHD", "1.400"]])
        XCTAssertEqual(parsed.items.map(\.name), ["STRAWBERRY FRES EYGP", "2+1 MRAI YGR 150G BT"])
        XCTAssertEqual(parsed.items.map(\.quantity), [2, 1])
        XCTAssertEqual(parsed.items.map(\.total.fils), [300, 1100])
        XCTAssertEqual(parsed.total, Money(fils: 1400))
        XCTAssertTrue(parsed.addsUp)
    }

    /// The same shop, by weight and with a discount on one item: what is paid is on the "Line Amt." row.
    func testSupermarketByWeightWithADiscountOnOneItem() {
        func rows(at: String = "@", total: String = "3.255", tax: String = "B") -> [[String]] {
            [["Tax Invoice"], ["Item", "Qty", "Price", "Total"],
             ["6281057005505"], ["NADEC CO CREAM 1 LTR pc", "2.400"], ["2612-ME FLY-24 DE T", "-0.600"], ["Line Amt.", "1", "1.800", "1.800", tax],
             ["9171269005301"], ["POTATO (IMPORT)"], ["1.116kg \(at) 0.475BHD/kg", "0.530"], ["Line Amt.", "1.116", "0.475", "0.530", tax],
             ["9165312009255"], ["BROCCOLI  FRESH"], ["1.057kg\(at) 0.875BHD/kg", "0.925"], ["Line Amt.", "1.057", "0.875", "0.925", "A"],
             ["Subtotal BHD", total], ["Total  BHD", total], ["2612-ME FLY-24 DE  0.600"], ["Cash", "-5.000"], ["Change", "1.745"],
             ["Number of Items:", "3.173"], ["Total Savings:", "0.600"],
             ["VAT%", "Net.Amt", "VAT", "Amount"], ["B", "0", "2.330", "0.000", "2.330"], ["A", "10", "0.841", "0.084", "0.925"],
             ["Member Account 2024000000012345."], ["Issued Points: 32.55"]]
        }
        for parsed in [scanned(rows()), scanned(rows(at: "8")), scanned(rows(total: "3. 255")), scanned(rows(tax: "8"))] {
            XCTAssertEqual(parsed.items.map(\.name), ["NADEC CO CREAM 1 LTR", "POTATO (IMPORT)", "BROCCOLI FRESH"])
            XCTAssertEqual(parsed.items.map(\.total.fils), [1800, 530, 925])
            XCTAssertEqual(parsed.items.map(\.quantity), [1, 1, 1])
            XCTAssertEqual(parsed.discount, .zero, "it is in the price of the cream")
            XCTAssertEqual(parsed.total, Money(fils: 3255))
            XCTAssertTrue(parsed.addsUp)
        }
        XCTAssertNotEqual(scanned(rows(total: "3?255")).total, Money(fils: 255_000), "dinars always have decimals")
    }

    /// The second slip was printed when something was added to the order.
    func testTwoSlipsInOnePhotoAreOneBill() {
        func slip(_ items: [[String]], _ total: String) -> [[String]] {
            [["Del. No. 18 Bill No.28536"], ["Waiter:DELIVERY"], ["18-Jun-2026", "10:01 PM"], ["QTY", "DESCRIPTION", "VALUE"]] + items + [["Total :", total]]
        }
        let first = slip([["1 Nuggets Meal", "1.400"], ["1 Mighty Burger Meal", "1.500"]], "2.90(")
        let second = slip([["4 Sun Cola", "0.600"]], "0.600")
        let misread: [[String]] = Array(first.dropLast()) + [["Rotal : 2.90u"]]
        let badHeader = misread.map { $0 == ["QTY", "DESCRIPTION", "VALUE"] ? ["DESCRTPTION", "VALUE"] : $0 }
        for top in [first, misread, badHeader] {
            let both = scanned(top + second + [["*** New Items Added ***"]])
            XCTAssertEqual(both.items.map(\.name), ["Nuggets Meal", "Mighty Burger Meal", "Sun Cola"])
            XCTAssertEqual(both.items.map(\.quantity), [1, 1, 4])
            XCTAssertEqual(both.total, Money(fils: 3500))
            XCTAssertTrue(both.addsUp)
        }
        // A price on the first slip was misread: nothing is lost, and the host is asked to check.
        let wrong = scanned(slip([["1 Nuggets Meal", "7.400"], ["1 Mighty Burger Meal", "1.500"]], "2.900") + second)
        XCTAssertEqual(wrong.items.count, 3)
        XCTAssertEqual(wrong.total, Money(fils: 3500))
        XCTAssertFalse(wrong.addsUp)
        XCTAssertEqual(scanned(second + second).total, Money(fils: 600), "the shop's copy isn't another bill")
    }

    func testNamesGoOnUnderTheirPrice() {
        let parsed = scanned([["Tax Invoice"], ["Dine In"], ["Date of Issue", "2026-06-19"], [">>PAID<<"], ["Description", "Total BD"],
                              ["7 OREO BLIZZARD ICE", "4.200"], ["CREAM (S)"], ["1 FROZEN YOGURT", "0.800"], ["ORIGINAL (S)"], ["Extra TOPPING", "0.200"],
                              ["2 FROZEN YOGURT", "1.600"], ["ORIGINAL (S)"], ["3 VANILLA CUP (S)", "0.900"], ["1 FROZEN YOGURT", "1.100"], ["ORIGINAL (M)"],
                              ["1 OREO BLIZZARD ICE", "0.900"], ["CREAM (M)"], ["Total Amount Due in", "9.700"], ["BD (Incl. VAT)"],
                              ["Card Collection", "9.700"], [">>> Total Received:", "9.700"], ["Change:", "0.000"], ["10% VAT COLLECTED", "BD 0.882"], ["Ref ID : 46"]])
        XCTAssertEqual(parsed.items.map(\.name), ["OREO BLIZZARD ICE CREAM (S)", "FROZEN YOGURT ORIGINAL (S)", "Extra TOPPING", "FROZEN YOGURT ORIGINAL (S)",
                                                  "VANILLA CUP (S)", "FROZEN YOGURT ORIGINAL (M)", "OREO BLIZZARD ICE CREAM (M)"])
        XCTAssertEqual(parsed.items.map(\.quantity), [7, 1, 1, 2, 3, 1, 1])
        XCTAssertEqual(parsed.total, Money(fils: 9700))
        XCTAssertEqual(parsed.vat, Money(fils: 882))
        XCTAssertTrue(parsed.vatIncluded && parsed.addsUp)
    }

    /// Keeta: the price is for one, the parts of a meal cost nothing, and the offers have no minus.
    func testDeliveryAppWithThePriceOfOne() {
        func rows(fee: String) -> [[String]] {
            [["Delivery"], ["#4668"], ["Est. meal ready at"], ["22:01"], ["Delivery note"], ["Deliver to me."], ["7 items"], ["Order note"], ["Need cutlery"],
             ["Qty", "Items", "Price(BHD)"], ["1x", "Prime", "2.850"], ["Classic Meal"], ["** No tomatoes no"], ["lettuce no onions"],
             ["1x", "Alsi cola", "-"], ["1x", "French fries", "-"], ["1x", "No Tomatoes", "-"],
             ["1x", "Prime", "2.000"], ["Classic"], ["Sandwich"], ["1x", "No Tomatoes", "-"],
             ["4x", "Prime", "2.850"], ["Classic Meal"], ["4x", "Alsi cola", "-"], ["4x", "French fries", "-"], ["4x", "No Tomatoes", "-"],
             ["1x", "Maison Fries", "0.550"], ["Item total", "16.800"], ["Delivery fee", fee], ["Service fee", "0.350"],
             ["Delivery fee offer", "0.890"], ["Voucher", "0.400"], ["Total (VAT incl.)", "16.750"]]
        }
        for fee in ["0.890", "0.8C0", "0 8° 0"] { // faded on the paper
            let parsed = scanned(rows(fee: fee))
            XCTAssertEqual(parsed.items.map(\.name), ["Prime Classic Meal", "Prime Classic Sandwich", "Prime Classic Meal", "Maison Fries"])
            XCTAssertEqual(parsed.items.map(\.quantity), [1, 1, 4, 1])
            XCTAssertEqual(parsed.items.map(\.total.fils), [2850, 2000, 11_400, 550])
            XCTAssertEqual(parsed.service, Money(fils: 1240))
            XCTAssertEqual(parsed.discount, Money(fils: 1290))
            XCTAssertEqual(parsed.total, Money(fils: 16_750))
            XCTAssertTrue(parsed.addsUp)
        }
    }

    func testATotalUnderAThumb() {
        let parsed = scanned([["Check## 10-064"], ["Cashier", "sofa table"], ["Last Added or Updated"], ["Qty", "Name", "Amount"],
                              ["1", "Ice white mocha", "2.600"], ["2", "Ice matcha latte", "5.600"], ["1", "Mademoiselle caramel", "3.100"], ["1", "Tropical gold", "2.800"],
                              ["1", "* Ice caramel macchiato", "2.800"], ["1", "* Still water", "0.800"], ["Sub Total :", "17.700 BHD"],
                              ["Total Amount (Excl. Vat) :", "16:372 BHD"], ["VAT 10% (Inc) :", "328 BHD"], ["Total Amount (Incl. Vat) :", "00 BHD"], ["AMOUNT", "BHD"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Ice white mocha", "Ice matcha latte", "Mademoiselle caramel", "Tropical gold", "Ice caramel macchiato", "Still water"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 2, 1, 1, 1, 1])
        XCTAssertEqual(parsed.total, Money(fils: 17_700))
        XCTAssertEqual(parsed.vat, Money(fils: 1328))
        XCTAssertTrue(parsed.vatIncluded && parsed.addsUp)
    }

    func testANameThatGoesOnWithTheNameOfTheNextItem() {
        let parsed = scanned([["Table 10"], ["Qty", "Product Name", "Total"], ["1", "Khoresh E Ghormeh Sabzi", "8.200"], ["1", "Chelo Kabab Koobideh", "6.800"], ["Rice"],
                              ["1", "Rice", "2.000"], ["1", "Mast O Mousir", "3.200"], ["1", "Coca Cola", "0.900"], ["2", "Bread", "0.440"],
                              ["Item(s) Sub Total", "BHD 19.582"], ["VAT 10%", "1.958"], ["Total", "BHD 21.540"], ["Balance", "BHD 21.540"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Khoresh E Ghormeh Sabzi", "Chelo Kabab Koobideh Rice", "Rice", "Mast O Mousir", "Coca Cola", "Bread"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 1, 1, 1, 1, 2])
        XCTAssertEqual(parsed.total, Money(fils: 21_540))
        XCTAssertTrue(parsed.vatIncluded && parsed.addsUp)
    }

    func testAQuantityStuckToTheName() {
        let parsed = scanned([["2Chicken Sandwich", "1.400"], ["7Up", "0.300"], ["Total", "1.700"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Chicken Sandwich", "7Up"])
        XCTAssertEqual(parsed.items.map(\.quantity), [2, 1])
    }

    func testShortDeliverySlip() {
        let parsed = scanned([["Del. No. 56 Bill No.27123"], ["Waiter:DELIVERY"], ["21-May-2026", "12:46 AM"], ["QTY", "DESCRIPTION", "VALUE"],
                              ["1 Crispy Meal W/Ch", "2.100"], ["1 Twister Offer Meal", "1.200"], ["1 SPL", "0.100"], ["1 Popcorn Meal", "1.400"], ["1 Onion Ring", "0.800"],
                              ["Total :", "5.600"], ["*** NEW ***"], ["P"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Crispy Meal W/Ch", "Twister Offer Meal", "SPL", "Popcorn Meal", "Onion Ring"])
        XCTAssertEqual(parsed.total, Money(fils: 5600))
        XCTAssertTrue(parsed.addsUp)
    }

    // MARK: Rules learnt from photos of Arabic and English receipts (the CORU set)

    /// Lulu: how many and the price of one, the Arabic name, then the name with the amount.
    func testQuantityRowAboveANameInTwoLanguages() {
        let parsed = scanned([["Hypermarket"], ["Tel :- 12345678"], ["9501100015228", "1 x", "0.75", "V6"], ["بطاطس سلاطة"], ["Oman Salad Chips 15gm", "0.75"],
                              ["6253015500063", "3x", "6.50", "VO"], ["مياه قلوية"], ["Alkalive Alkaline Water", "19.50"],
                              ["Total", "20.25"], ["Items:", "4"], ["Riyals", "50.00"], ["Change", "29.75"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Oman Salad Chips 15gm", "Alkalive Alkaline Water"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 3])
        XCTAssertEqual(parsed.service, .zero)
        XCTAssertTrue(parsed.addsUp)
    }

    func testStarsInFrontOfPrices() {
        let parsed = scanned([["Date: 20.09.2021"], ["Time: 16.49"], ["8682864827263"], ["U1737AZ", "Knitted", "%14", "*249,00"], ["8682863324558"], ["U4571AZ", "Bermuda", "%14", "*50,00"],
                              ["TOTAL", "x299,00"], ["TAX", "x36,72"], ["CREDIT CARD", "*299,00"]])
        XCTAssertEqual(parsed.items.map(\.name), ["U1737AZ Knitted", "U4571AZ Bermuda"])
        XCTAssertEqual(parsed.total, Money(fils: 299_000))
        XCTAssertTrue(parsed.vatIncluded && parsed.addsUp)
    }

    func testTheTotalIsFoundFromTheSums() {
        // Its word is missing: given, less the change.
        let given = scanned([["Tea", "30.00"], ["Cake", "40.00"], ["70.00"], ["Pound", "100.00"], ["Change", "30.00"]])
        XCTAssertEqual(given.total, Money(fils: 70_000))
        XCTAssertEqual(given.items.count, 2)
        // Its dot is missing.
        XCTAssertEqual(scanned([["Shirt", "99.00"], ["Trousers", "199.00"], ["TOTAL", "*29800"]]).total, Money(fils: 298_000))
        XCTAssertEqual(scanned([["Tea", "1.255"], ["Cake", "2.000"], ["Total", "3255"]]).total, Money(fils: 3255))
        // Paid exactly, and the total was misread.
        XCTAssertEqual(scanned([["Coffee", "6.00"], ["Dates", "58.60"], ["Total:", "39.60"], ["Credit Card", "59.60"], ["Total Tendered:", "59.60"], ["Change Due:", "0.00"]]).total,
                       Money(fils: 59_600))
        // The words are one row off.
        let shifted = scanned([["Jacket", "89.00"], ["Total Items", "78.07"], ["Total Without VAT", "10.93"], ["Sales VAT (14%)", "89.00"], ["Total Amount"]])
        XCTAssertEqual(shifted.total, Money(fils: 89_000))
        XCTAssertEqual(shifted.vat, Money(fils: 10_930))
    }

    func testOneLetterMisread() {
        let parsed = scanned([["Water", "6.00"], ["Bread", "4.00"], ["Suntotal", "10.00"], ["Dalivery", "2.00"], ["Discourt", "1.00"], ["Totai", "11.00"]])
        XCTAssertEqual(parsed.items.map(\.name), ["Water", "Bread"])
        XCTAssertEqual(parsed.service, Money(fils: 2000))
        XCTAssertEqual(parsed.discount, Money(fils: 1000))
        XCTAssertTrue(parsed.addsUp)
    }

    func testTwoThingsWithOnlyABarcodeAndTheSamePrice() {
        let parsed = scanned([["165764503", "1 X", "690.00", "690.00"], ["165764500", "1 X", "690.00", "690.00"], ["Total :", "1,380.00"]])
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertTrue(parsed.addsUp)
    }

    func testTipsClocksAndPricesOnOtherSides() {
        let tip = scanned([["2 SAUV BLANC", "18.00"], ["1 VEGGIE SANDWICH", "11.00"], ["Sub Total:", "29.00"], ["Tax", "1.80"], ["GRATUITY 18", "5.22"], ["06/02 2:44pTOTAL :", "36.02"]])
        XCTAssertEqual(tip.service, Money(fils: 5220))
        XCTAssertTrue(tip.addsUp)
        let sizes = scanned([["QTY", "SIZE", "PRICE", "Disc", "PRICE"], ["Sweatshirt"], ["1", "3XL", "720.00", "360.00", "360.00"], ["Shoes"], ["1", "42", "1250.00", "750.00", "500.00"], ["Total:", "860.00"]])
        XCTAssertEqual(sizes.items.map(\.name), ["Sweatshirt", "Shoes"])
        XCTAssertEqual(sizes.items.map(\.quantity), [1, 1])
        XCTAssertTrue(sizes.addsUp)
        let around = scanned([["DOTS"], ["44.00", "2 pcs @ 22.00"], ["Gum", "6.00"], ["Total", "50. 00"]])
        XCTAssertEqual(around.items.map(\.quantity), [2, 1])
        XCTAssertTrue(around.addsUp)
    }

    // MARK: Tips for a better photo

    /// A grid of paper with the given share of it in a deep shadow.
    private func squares(paper: Double = 0.75, inShadow: Double) -> [Double] {
        let count = ReceiptPhotoTip.columns * ReceiptPhotoTip.rows, dark = Int(Double(count) * inShadow)
        return Array(repeating: 0.1, count: dark) + Array(repeating: paper, count: count - dark)
    }

    func testAShadowOrADarkPhotoIsNoticed() {
        XCTAssertEqual(ReceiptPhotoTip.light(squares(inShadow: 0.45)), .shadow)
        XCTAssertEqual(ReceiptPhotoTip.light(squares(paper: 0.2, inShadow: 0)), .dark)
        XCTAssertNil(ReceiptPhotoTip.light(squares(inShadow: 0.05)), "a logo or a barcode")
        XCTAssertNil(ReceiptPhotoTip.light(squares(paper: 0.5, inShadow: 0)), "a dim room is fine")
        XCTAssertNil(ReceiptPhotoTip.light([]))
    }

    func testATipIsShownOnlyWhenTheScanWentWrong() {
        let good = ReceiptParser.parse(["Tea   0.500", "Total   0.500"])
        let wrong = ReceiptParser.parse(["Tea   0.500", "Total   0.900"])
        let nothing = ReceiptParser.parse(["Tax Invoice"])
        XCTAssertNil(ReceiptPhotoTip.tip(for: good, light: .shadow), "it was read, so say nothing")
        XCTAssertEqual(ReceiptPhotoTip.tip(for: wrong, light: .shadow), .shadow)
        XCTAssertNil(ReceiptPhotoTip.tip(for: wrong, light: nil), "the lines already ask to be checked")
        XCTAssertEqual(ReceiptPhotoTip.tip(for: nothing, light: nil), .unclear)
        XCTAssertEqual(ReceiptPhotoTip.tip(for: nothing, light: .dark), .dark)
    }

    // MARK: Directions while pointing the camera

    private func paper(_ left: Double = 0.3, _ top: Double = 0.1, _ right: Double = 0.7, _ bottom: Double = 0.9) -> [CGPoint] {
        [CGPoint(x: left, y: top), CGPoint(x: right, y: top), CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom)]
    }

    /// Shows the guide the same picture for some time. True if it would take the photo.
    private func point(_ guide: inout ReceiptGuide, _ look: ReceiptGuide.Look, from start: Double = 100, seconds: Double) -> Bool {
        var takes = false
        for step in 0...Int(seconds / 0.125) { takes = guide.look(look, at: start + Double(step) * 0.125) || takes }
        return takes
    }

    func testThePhotoIsTakenWhenEverythingIsRight() {
        var guide = ReceiptGuide()
        XCTAssertFalse(point(&guide, .init(corners: paper()), seconds: 0.5), "not at once")
        XCTAssertEqual(guide.direction, .ready)
        XCTAssertTrue(point(&guide, .init(corners: paper()), from: 100.6, seconds: 1))
    }

    func testThePhotoIsNeverTakenUntilThen() {
        let looks: [(ReceiptGuide.Look, ReceiptGuide.Direction)] = [
            (.init(corners: nil), .findReceipt),
            (.init(corners: paper(0.3, 0, 0.7, 0.9)), .moveBack),
            (.init(corners: paper(0.4, 0.4, 0.6, 0.7)), .moveCloser),
            (.init(corners: paper(), light: .dark), .dark),
            (.init(corners: paper(), light: .shadow), .shadow),
            (.init(corners: paper(), isFocused: false), .holdStill),
        ]
        for (look, direction) in looks {
            var guide = ReceiptGuide()
            XCTAssertFalse(point(&guide, look, seconds: 60), direction.text)
            XCTAssertEqual(guide.direction, direction)
        }
        var guide = ReceiptGuide()
        for step in 0..<200 { // a shaking hand
            let shake = step % 2 == 0 ? 0.0 : 0.03
            XCTAssertFalse(guide.look(.init(corners: paper(0.3 + shake, 0.1, 0.7 + shake, 0.9)), at: 100 + Double(step) * 0.125))
        }
        XCTAssertEqual(guide.direction, .holdStill)
    }

    func testDirectionsDoNotFlicker() {
        var guide = ReceiptGuide()
        _ = point(&guide, .init(corners: paper(), light: .shadow), seconds: 1)
        _ = guide.look(.init(corners: nil), at: 101.1) // the paper is lost for one picture
        XCTAssertEqual(guide.direction, .shadow)
    }

    func testTheReasonStaysAfterAPhotoThatCouldNotBeRead() {
        var guide = ReceiptGuide()
        guide.startAgain(.unclear, at: 100)
        XCTAssertFalse(point(&guide, .init(corners: paper()), seconds: 2.25))
        XCTAssertEqual(guide.direction, .layFlat)
        XCTAssertTrue(point(&guide, .init(corners: paper()), from: 102.5, seconds: 1.5))
    }

    func testTheNextPartOfALongReceiptMayRunOffThePicture() {
        var guide = ReceiptGuide()
        guide.allowsCutOff = true
        XCTAssertTrue(point(&guide, .init(corners: paper(0.2, 0, 0.8, 1)), seconds: 2))
    }

    /// Only the paper counts: the dark table around it isn't a shadow.
    func testLightIsMeasuredOnThePaper() {
        let table = ReceiptGuide.squares(corners: paper()) { x, y in (0.3...0.7).contains(x) && (0.1...0.9).contains(y) ? 0.8 : 0.05 }
        XCTAssertEqual(table.count, ReceiptPhotoTip.columns * ReceiptPhotoTip.rows)
        XCTAssertNil(ReceiptPhotoTip.light(table))
        let shadow = ReceiptGuide.squares(corners: paper()) { x, _ in x > 0.5 ? 0.1 : 0.8 }
        XCTAssertEqual(ReceiptPhotoTip.light(shadow), .shadow)
    }

    // MARK: Choosing and paying

    private let one = ReceiptItem.partsPerPiece

    private func receipt(extras: Int = 0, discount: Int = 0) -> Qattah {
        var qattah = Qattah(id: "q", title: "Dinner", kind: .itemised, hostId: "h", participantIds: ["h", "a", "b"])
        qattah.items = [
            ReceiptItem(id: "chips", name: "Chips", unitPrice: Money(fils: 200), quantity: 4),
            ReceiptItem(id: "pizza", name: "Pizza", unitPrice: Money(fils: 3200)),
        ]
        qattah.extras = Money(fils: extras)
        qattah.discount = Money(fils: discount)
        qattah.total = qattah.billTotal
        return qattah
    }

    /// Pays what the choice costs, like the pay screen does.
    private func pay(_ choice: [String: Int], by person: String, in qattah: inout Qattah) throws {
        var preview = qattah
        let due = try preview.choose(choice, by: person)
        try QattahPaymentService.apply(due, for: choice, by: person, to: &qattah)
    }

    func testEachPersonPaysForTheQuantityTheyHad() throws {
        var qattah = receipt()
        XCTAssertTrue(qattah.isPicking)
        try pay(["chips": one], by: "a", in: &qattah)
        XCTAssertEqual(qattah.paid["a"], Money(fils: 200))
        XCTAssertEqual(qattah.partsLeft(of: qattah.items[0]), 3 * one)
        // Paying needs nobody else: b can pay too, and it isn't settled until all is chosen.
        try pay(["chips": 3 * one], by: "b", in: &qattah)
        XCTAssertEqual(qattah.paid["b"], Money(fils: 600))
        XCTAssertTrue(qattah.isPicking)
        XCTAssertFalse(qattah.isSettled)
        XCTAssertEqual(qattah.amountLeft, Money(fils: 3200))
    }

    func testAPieceCanBeSharedAndTheBillAddsUpExactly() throws {
        var qattah = receipt(extras: 401, discount: 100)
        try pay(["pizza": one / 3, "chips": one], by: "a", in: &qattah)
        try pay(["pizza": one / 3, "chips": 2 * one], by: "b", in: &qattah)
        XCTAssertEqual(try qattah.choose(["pizza": one / 3, "chips": one], by: "h"), qattah.shares["h"])
        qattah.paid["h"] = qattah.shares["h"]
        XCTAssertTrue(qattah.isSettled)
        XCTAssertEqual(qattah.collected, qattah.total)
    }

    func testNobodyCanTakeMoreThanIsLeft() throws {
        var qattah = receipt()
        try pay(["chips": 3 * one], by: "a", in: &qattah)
        XCTAssertThrowsError(try pay(["chips": 2 * one], by: "b", in: &qattah)) {
            XCTAssertEqual($0 as? Qattah.ChoiceError, .notEnoughLeft("Chips"))
        }
        XCTAssertNil(qattah.paid["b"])
    }

    func testAMemberCanAddMoreButNotTakeBack() throws {
        var qattah = receipt()
        try pay(["chips": one], by: "a", in: &qattah)
        try pay(["chips": 2 * one], by: "a", in: &qattah)
        XCTAssertEqual(qattah.paid["a"], Money(fils: 400))
        XCTAssertThrowsError(try qattah.choose(["chips": one], by: "a")) {
            XCTAssertEqual($0 as? Qattah.ChoiceError, .alreadyPaid)
        }
    }

    func testTheHostCanChangeTheirChoice() throws {
        var qattah = receipt()
        _ = try qattah.choose(["pizza": one], by: "h")
        XCTAssertEqual(qattah.shares["h"], Money(fils: 3200))
        _ = try qattah.choose(["chips": one], by: "h")
        XCTAssertEqual(qattah.shares["h"], Money(fils: 200))
        _ = try qattah.choose([:], by: "h")
        XCTAssertNil(qattah.shares["h"])
        XCTAssertTrue(qattah.isPicking)
    }

    func testAWrongAmountIsNotCharged() throws {
        var qattah = receipt()
        XCTAssertThrowsError(try QattahPaymentService.apply(Money(fils: 1), for: ["pizza": one], by: "a", to: &qattah))
        XCTAssertThrowsError(try QattahPaymentService.apply(Money(fils: 1), for: nil, by: "a", to: &qattah))
        qattah.status = .closed
        XCTAssertThrowsError(try QattahPaymentService.apply(Money(fils: 3200), for: ["pizza": one], by: "a", to: &qattah))
        XCTAssertNil(qattah.paid["a"])
    }

    func testAReceiptFinalisedByAnOlderVersionStillWorks() throws {
        var qattah = receipt()
        qattah.shares = ["h": .zero, "a": Money(fils: 3000), "b": Money(fils: 1000)]
        qattah.paid = ["h": .zero]
        XCTAssertFalse(qattah.isPicking)
        try QattahPaymentService.apply(Money(fils: 3000), for: nil, by: "a", to: &qattah)
        XCTAssertFalse(qattah.isSettled)
        try QattahPaymentService.apply(Money(fils: 1000), for: nil, by: "b", to: &qattah)
        XCTAssertTrue(qattah.isSettled)
    }

    func testPartsAreShownAsFractions() {
        XCTAssertEqual([0, one, one / 2, one * 3 / 2, one / 3, one / 7, one * 8 / 7, 2 * one].map(ReceiptItem.text(parts:)),
                       ["0", "1", "½", "1½", "⅓", "1/7", "1 1/7", "2"])
    }

    // MARK: Receipts that were read wrong once

    /// Quantities as "1.0", codes and VAT notes under each item, and VAT tables at the end.
    private let cafeReceipt: [[String]] = [
        ["Tax Invoice"], ["TRN: 200000000000002"], ["Doc Date:28 Dec 2026"], ["Discount Type:", "-"],
        ["Item Name", "Qty", "Value"],
        ["TURKEY.", "1.0", "1.200"], ["DRC009002"], ["@ VAT 10 %"],
        ["CHICKEN MAYONNAISE.", "1.0", "0.800"], ["DRC009003"], ["@ VAT 10 %"],
        ["KARAK SAFFRON SMALL", "2.0", "1.000"], ["DRC006021"], ["@ VAT 10 %"],
        ["Gross Amount", "3.000"], ["Discount", "0.000"], ["Amount Excl. VAT", "2.727"],
        ["VAT Amount", "0.273"], ["Amount Inc. VAT", "3.000"], ["Change", "0.000"],
        ["VAT Breakup"], ["VAT%", "Net. Amt", "VAT", "Amount"],
        ["10 %", "2.727", "0.273", "3.000"], ["0 %", "0.000", "0.000", "0.000"], ["Exempt", "0.000", "0.000", "0.000"],
        ["Payment Breakup"], ["EazyPay", "3.000"], ["Prices are inclusive of VAT"], ["الاسعار تشمل الضريبة"],
    ]

    func testQuantitiesWithOneDecimalAndVatTables() {
        let parsed = scanned(cafeReceipt)
        XCTAssertEqual(parsed.items.map(\.name), ["TURKEY", "CHICKEN MAYONNAISE", "KARAK SAFFRON SMALL"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 1, 2])
        XCTAssertEqual(parsed.items.map(\.total.fils), [1200, 800, 1000])
        XCTAssertEqual(parsed.vat, Money(fils: 273))
        XCTAssertTrue(parsed.vatIncluded)
        XCTAssertEqual(parsed.total, Money(fils: 3000))
        XCTAssertTrue(parsed.addsUp)
    }

    private let appOrder: [[String]] = [
        ["Order summary"],
        ["1x", "Chicken Mushroom Quesadilla", "BHD 2.350"], ["1x", "Crispy Tempura Prawn Sushi", "BHD 3.500"],
        ["1x", "Lemon Cheesecake", "BHD 2.200"], ["1x", "Slider Beef With Wedges", "BHD 2.200"],
        ["See less ^"], ["Subtotal", "BHD 10.250"], ["Voucher/promo code", "Extra Voucher", "-BHD 1.000"],
        ["Service fee", "BHD 0.308"], ["Delivery fee", "BHD 0.590", "Free"], ["Total", "BHD 9.550"],
        ["VAT 10% included", "BHD 1.590 off applied"], ["Got it"],
    ]

    /// A button under the items, a crossed-out fee, and a total rounded by 8 fils.
    func testDeliveryAppScreenshot() {
        let parsed = scanned(appOrder)
        XCTAssertEqual(parsed.items.map(\.name), ["Chicken Mushroom Quesadilla", "Crispy Tempura Prawn Sushi",
                                                  "Lemon Cheesecake", "Slider Beef With Wedges"])
        XCTAssertEqual(parsed.service, Money(fils: 308))
        XCTAssertEqual(parsed.discount, Money(fils: 1000))
        XCTAssertEqual(parsed.vat, .zero)
        XCTAssertEqual(parsed.total, Money(fils: 9550))
        XCTAssertTrue(parsed.addsUp)
    }

    /// Words the app doesn't know: the sums show which line is the fee and which the total.
    func testUnknownWordsAreUnderstoodFromTheSums() {
        let parsed = scanned([
            ["Mix Grill", "3.000"], ["Mint Lemonade", "1.500"],
            ["Food Cost", "4.500"], ["Eco levy", "0.350"], ["Settle", "4.850"], ["WALLET", "4.850"],
        ])
        XCTAssertEqual(parsed.items.map(\.name), ["Mix Grill", "Mint Lemonade"])
        XCTAssertEqual(parsed.service, Money(fils: 350))
        XCTAssertEqual(parsed.total, Money(fils: 4850))
    }

    /// A bilingual order summary whose total is called "Total Paid", with 1 fils of rounding.
    func testTotalPaidIsTheTotal() {
        let parsed = scanned([
            ["Payment / الدفع:", "Apple Pay CREDIT CARD"],
            ["Item / الصنف", "Unit Price / سعر الوحدة", "Qty / الكمية", "Total / المجموع"],
            ["Classic Rocket", "2.200 BHD", "x1", "2.200 BHD"], ["Original - أورجنال + Without Jalapeno - بدون هالبينو"],
            ["Bazooka Golden Box", "3.700 BHD", "x1", "3.700 BHD"], ["Normal - عادي + Kinza Lemon - كينزا ليمون"],
            ["Bazooka Snack Meal", "2.000 BHD", "x1", "2.000 BHD"], ["Original - أورجنال"],
            ["VAT / ضريبة القيمة المضافة", "0.718 BHD"], ["Subtotal Include Vat/مبلغ الطلب شامل الضريبة", "7.900 BHD"],
            ["Delivery Fee / رسوم التوصيل", "0.099 BHD"], ["Total Paid / الإجمالي المدفوع", "8.000 BHD"],
            ["Prices are 10% VAT Inclusive / الأسعار شاملة ضريبة القيمة المضافة"],
        ])
        XCTAssertEqual(parsed.items.map(\.name), ["Classic Rocket", "Bazooka Golden Box", "Bazooka Snack Meal"])
        XCTAssertEqual(parsed.vat, Money(fils: 718))
        XCTAssertTrue(parsed.vatIncluded)
        XCTAssertEqual(parsed.service, Money(fils: 99))
        XCTAssertEqual(parsed.total, Money(fils: 8000))
        XCTAssertTrue(parsed.addsUp)
    }

    /// "Total paid" can also be the cash that was handed over.
    func testAPlainTotalIsBetterThanTotalPaid() {
        let parsed = ReceiptParser.parse(["Pizza  3.000", "Juice  1.000", "Total  4.000", "Total paid  10.000", "Change  6.000"])
        XCTAssertEqual(parsed.total, Money(fils: 4000))
        XCTAssertTrue(parsed.addsUp)
    }

    // MARK: Someone removed after choosing

    func testItemsOfSomeoneRemovedAreFreeAgain() throws {
        var qattah = receipt()
        _ = try qattah.choose(["pizza": one], by: "a") // confirmed, never paid
        XCTAssertThrowsError(try qattah.choose(["pizza": one], by: "b"))
        XCTAssertFalse(qattah.canUndoRemoving(["a"]), "someone else may take them")
        XCTAssertTrue(qattah.canUndoRemoving(["b"]), "chose nothing")

        try qattah.setPeople(["b"])
        XCTAssertEqual(qattah.picks, [:])
        XCTAssertEqual(qattah.shares, [:])
        XCTAssertTrue(qattah.isPicking)
        try pay(["pizza": one, "chips": 4 * one], by: "b", in: &qattah)
        XCTAssertEqual(qattah.paid["b"], qattah.total)
        XCTAssertTrue(qattah.isSettled)
    }

    func testRemovingSomeoneKeepsWhatTheOthersChose() throws {
        var qattah = receipt()
        _ = try qattah.choose(["chips": one], by: "a")
        _ = try qattah.choose(["pizza": one], by: "b")
        try qattah.setPeople(["b"])
        XCTAssertEqual(qattah.picks, ["b": ["pizza": one]])
        XCTAssertEqual(qattah.shares, ["b": Money(fils: 3200)])
    }

    // MARK: A number in front, with a quantity column

    /// Short names used to end the app: the place of "2 x" was looked up in the name after it was cut.
    func testShortNamesAfterANumberInAQuantityColumn() {
        let parsed = ReceiptParser.parse(["Item   Qty   Amount", "2 x Tea   0.600", "12 x Tea   3.600", "3 x شاي   0.900", "Total   5.100"])
        XCTAssertEqual(parsed.items.map(\.name), ["Tea", "Tea", "شاي"])
        XCTAssertEqual(parsed.items.map(\.quantity), [2, 12, 3])
    }

    func testABareNumberInFrontIsTheLineNumberInAQuantityColumn() {
        let parsed = ReceiptParser.parse(["Item   Qty   Amount", "1 Mixed grill   4.500", "2 Lemon mint   1.200", "Total   5.700"])
        XCTAssertEqual(parsed.items.map(\.name), ["Mixed grill", "Lemon mint"])
        XCTAssertEqual(parsed.items.map(\.quantity), [1, 1])
    }
}
