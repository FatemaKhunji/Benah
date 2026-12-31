// ReferenceFinderTests.swift
// Finding the reference number in the text of a payment screenshot.

import SwiftUI
import XCTest
@testable import Benah

/// Invented texts only, never a real receipt.
final class ReferenceFinderTests: XCTestCase {
    private func find(_ rows: String...) -> String? { ReferenceFinder.reference(in: rows) }

    func testTheValueBesideOrUnderItsLabel() {
        XCTAssertEqual(find("Payment successful", "BHD 50.000", "Reference Number: 004512009871", "28 Dec 2026 14:20"), "004512009871")
        XCTAssertEqual(find("Reference", "FT26-00AB-1234", "Amount 50.000"), "FT26-00AB-1234")
        XCTAssertEqual(find("Ref No. 0012345678 Copy"), "0012345678")
        XCTAssertEqual(find("Transaction Reference # TRX00981234"), "TRX00981234")
        XCTAssertEqual(find("Transaction ID", "99887766554"), "99887766554")
        XCTAssertEqual(find("RRN 636212345678"), "636212345678")
        XCTAssertEqual(find("ref no", "aB12345x"), "aB12345x", "letters stay as shown")
    }

    /// ila shows no reference on its PDF, only in the file name. Invented names and numbers.
    func testTheReferenceInAFileName() {
        let iban = "BH00TEST00000000000000"
        func name(_ text: String) -> String? { ReferenceFinder.reference(inFileName: text) }
        XCTAssertEqual(name("transaction-\(iban)-TEST260115000123.pdf"), "TEST260115000123")
        XCTAssertEqual(name("Transaction-\(iban.lowercased())-test260115000123.PDF"), "TEST260115000123")
        for copy in [" 2", " (1)", "(1)", "-1", "_1", " 12"] {
            XCTAssertEqual(name("transaction-\(iban)-TEST260115000123\(copy).pdf"), "TEST260115000123", copy)
        }
        for wrong in ["transaction-\(iban)-TEST261315000123.pdf", "transaction-\(iban)-TEST260230000123.pdf", // no such day
                      "transaction-\(iban).pdf", "\(iban).pdf", "transaction-\(iban)-\(iban).pdf", // only an IBAN
                      "TEST260115000123.pdf", "transaction-TEST260115000123.pdf", "receipt-\(iban)-TEST260115000123.pdf",
                      "Transfer Receipt 260115000123.pdf", "e-statement_2026-01-15.pdf", "transaction-\(iban)-TEST26011500012.pdf",
                      "transaction-\(iban)-TEST2601150001234.pdf", "transaction-\(iban)-TEST260115000123.png", "IMG_0123.HEIC", ""] {
            XCTAssertNil(name(wrong), wrong)
        }
    }

    /// Al Salam's page in Arabic: small grey labels on the right, the value under each.
    @MainActor private func arabicPage(_ reference: String?, isDark: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1179, height: 2556), ink = UIColor(white: isDark ? 1 : 0.05, alpha: 1)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: isDark ? 0.08 : 1, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var y = 200.0
            func draw(_ text: String, _ font: UIFont, _ color: UIColor, then space: Double) {
                let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                line.draw(at: CGPoint(x: size.width - 60 - line.size().width, y: y))
                y += space
            }
            draw("بنك السلام  Al Salam Bank", .systemFont(ofSize: 44, weight: .semibold), ink, then: 160)
            draw("تفاصيل العملية", .systemFont(ofSize: 70, weight: .bold), ink, then: 150)
            var fields = [("حساب الائتمان", "123400005678"), ("مبلغ الاستلام", "BHD 12.345"), ("سعر صرف العملة", "-"), ("التاريخ المستقبلي", "2026-01-15")]
            if let reference { fields.append(("رقم المرجع", reference)) }
            fields += [("تفاصيل العملية", "OwnAccount"), ("تاريخ العملية", "17:55:47 2026-01-15")]
            for (label, value) in fields {
                draw(label, .systemFont(ofSize: 34), UIColor(white: 0.55, alpha: 1), then: 46)
                draw(value, .systemFont(ofSize: 44, weight: .bold), ink, then: 119)
            }
        }
    }

    @MainActor func testReadsAnArabicBankPage() async {
        for (reference, isDark) in [("FT26015ABC1D", false), ("FT26001XYZ89", true), ("1234567890-BP1234567890ABCD", false)] {
            let found = await ReceiptScanner.reference(in: arabicPage(reference, isDark: isDark))
            XCTAssertEqual(found, reference)
        }
    }

    @MainActor func testThePageComesBeforeTheFileName() async {
        let file = "transaction-BH00TEST00000000000000-TEST260115000123.pdf"
        let printed = await ReceiptScanner.reference(in: arabicPage("FT26015ABC1D"), fileName: file)
        XCTAssertEqual(printed, "FT26015ABC1D")
        let named = await ReceiptScanner.reference(in: arabicPage(nil), fileName: file)
        XCTAssertEqual(named, "TEST260115000123")
        let nothing = await ReceiptScanner.reference(in: arabicPage(nil), fileName: "receipt.pdf")
        XCTAssertNil(nothing)
    }

    func testArabic() {
        XCTAssertEqual(find("رقم المرجع: ٠٠٤٥١٢٠٠٩٨٧١"), "004512009871")
        XCTAssertEqual(find("004512009871 الرقم المرجعي"), "004512009871", "the label is on the right")
        XCTAssertEqual(find("رقم العملية", "TRX00981234"), "TRX00981234")
    }

    func testTheReferenceComesBeforeOtherNumbers() {
        XCTAssertEqual(find("Transaction ID 99887766554", "RRN 636212345678", "Reference No 004512009871"), "004512009871")
        XCTAssertEqual(find("Reference No 004512009871", "Reference No 004512009872"), "004512009871", "the first on the page")
        XCTAssertEqual(find("Reference No 004512009871", "Ref 004512009871"), "004512009871")
    }

    /// Laid out like a bank's transfer receipt: the label, and its value on the next line.
    private static let bankReceipt = [
        "Mobile Number", "+973XXXXXXXX", "Alias", "Sara Test", "Credit Account", "BH** TEST **** **** **56 78",
        "Credit Amount", "BHD 1.000", "FX Conversion", "1", "Future Date", "2026-01-15",
        "FT Reference", "FT26015ABC1D", "EFTS Reference", "ABCDEFGH1234X5YZ", "Transfer Type", "Fawri+",
    ]

    func testABankReceiptWithTwoReferences() {
        XCTAssertEqual(ReferenceFinder.reference(in: Self.bankReceipt), "FT26015ABC1D")
        XCTAssertEqual(find("EFTS Reference", "ABCDEFGH1234X5YZ", "FT Reference", "FT26015ABC1D"), "FT26015ABC1D", "in any order")
        XCTAssertEqual(find("RRN 636212345678", "Transaction ID 99887766554", "Fawateer Reference FW12345678"), "FW12345678")
        XCTAssertEqual(find("RRN 636212345678", "Transaction ID 99887766554"), "99887766554")
        XCTAssertEqual(find("FT Reference", "50.000", "EFTS Reference", "ABCDEFGH1234X5YZ"), "ABCDEFGH1234X5YZ", "the first isn't a reference")
        // An FT number has a shape nothing else has, so it counts without its label, but only in
        // the second reading: the first may not have understood the labels around it.
        let withoutLabels = Self.bankReceipt.filter { !$0.hasSuffix("Reference") }
        XCTAssertEqual(ReferenceFinder.reference(in: withoutLabels), "FT26015ABC1D")
        XCTAssertNil(ReferenceFinder.reference(in: withoutLabels, withoutLabel: false))
        XCTAssertNil(ReferenceFinder.reference(in: withoutLabels.filter { !$0.hasPrefix("FT") }), "other numbers need their label")
    }

    func testATransferNumberWithoutItsLabel() {
        XCTAssertEqual(find("BHD 1.000", "FT26366ZZZZ9", "OwnAccount"), "FT26366ZZZZ9")
        XCTAssertEqual(find("gallü", "FT26001XYz89"), "FT26001XYZ89", "a capital read as a small letter")
        XCTAssertEqual(find("رقم المرجع", "FT26001XYz89"), "FT26001XYZ89")
        XCTAssertEqual(find("FT26015ABC1D", "FT26015ABC1D"), "FT26015ABC1D", "the same one twice")
        XCTAssertNil(find("FT26015ABC1D", "FT26015ABC2D"), "two different ones")
        XCTAssertEqual(find("FT26015ABC1D", "Reference No 004512009871"), "004512009871", "a labelled one wins")
        for wrong in ["FT26000ABC1D", "FT26367ABC1D", "FT26015ABC1", "FT26015ABC1D2", "XFT26015ABC1D", "FT2601", "SOFT26015ABCD"] {
            XCTAssertNil(find("BHD 1.000", wrong), wrong)
        }
    }

    func testLabelsWithOtherWords() {
        for label in ["FT Reference", "Bank Transfer Reference Number", "Payment Ref.", "Ref #", "Ref.No.", "ReferenceNo:", "Referonce No",
                      "FT Reterence", "Transaction Reference No.", "رقم مرجع التحويل", "مرجع التحويل", "الرقم المرجعي للعملية",
                      "رقم الحوالة", "رقم التحويل", "رقم المعاملة", "Reference No الرقم المرجعي"] {
            XCTAssertEqual(find(label, "FT26015ABC1D"), "FT26015ABC1D", label)
            XCTAssertEqual(find("\(label) FT26015ABC1D"), "FT26015ABC1D", label)
        }
    }

    func testNeverWhatTheSenderTypedOrSomebodyElsesNumber() {
        for label in ["Customer Reference", "Beneficiary Reference No", "Beneficlary Reference", "Reference / Remarks", "Payment Purpose", "Notes", "Remarks",
                      "Account Reference", "Mobile Number", "Credit Account",
                      "مرجع المستفيد", "ملاحظات", "الغرض من التحويل", "رقم الحساب", "رقم الهاتف"] {
            XCTAssertNil(find(label, "FT26015ABC1D"), label)
            XCTAssertNil(find("\(label) FT26015ABC1D"), label)
        }
        for label in ["Preference", "Transfer Type", "Transfer to"] {
            XCTAssertNil(ReferenceFinder.reference(in: [label, "FT26015ABC1D"], withoutLabel: false), "\(label) isn't a reference's label")
        }
        for value in ["BH** TEST **** **** **56 78", "BH**TEST********5678", "BHXXTESTXXXX12345678", "+973XXXXXXXX", "+973XXXX1234", "973XXXX5678", "BHD 1.000", "Sara Test"] {
            XCTAssertNil(find("FT Reference", value), value)
        }
    }

    /// The whole path on a drawn screenshot: pale grey labels on a dark, tall screen.
    @MainActor func testReadsADarkScreenshot() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1179, height: 2556)
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hex: 0x101418).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var y = 330.0
            for (index, text) in Self.bankReceipt.enumerated() {
                let isLabel = index % 2 == 0
                (text as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: isLabel ? 36 : 45, weight: isLabel ? .regular : .bold),
                    .foregroundColor: isLabel ? UIColor(hex: 0x7C828A) : .white,
                ])
                y += isLabel ? 54 : 110
            }
        }
        let picked = try XCTUnwrap(picture.pngData().flatMap(UIImage.init(data:)))
        let rows = try await ReceiptScanner.privateRows(in: picked)
        XCTAssertEqual(ReferenceFinder.reference(in: rows), "FT26015ABC1D", rows.joined(separator: " | "))
    }

    /// Laid out like a BenefitPay receipt: the value on the right of its label.
    private static func benefitRows(_ value: String, label: String = "Ref#") -> [String] {
        ["Sent Amount", "1.000 BHD", "Date  15 Jan 2026 - 10:20", "Transaction Type  Fawri+", "Status  Success", "From  Test Sara",
         "To Alias  Test Noor", "To IBAN  BH00TEST**********1234", "\(label)  \(value)", "Favorite Transaction"]
    }

    private static let benefitValues = [
        "1234567890-BP1234567890ABCD", "9731234567-BP2026011512WXYZ", "3912345678-BP3912345678AKPT", "2026011512-BP0000000001MTHA",
        "4111111111-BP1111111111KIMX", "1000000000-BP5000000000BHDD", "6362123456-BP7890123456EPCX", "5550001112-BP2223334445HMTA",
        "8080808080-BP9090909090QRSV", "7777777777-BP1212121212FGJL", "2468013579-BP1357924680CEAB", "1122334455-BP5544332211NRUD",
    ]

    func testBenefitPayReferences() {
        for value in Self.benefitValues {
            XCTAssertEqual(ReferenceFinder.reference(in: Self.benefitRows(value)), value)
            for label in ["Ref #", "Ref", "Reft", "Ret#", "Rof#", ""] {
                XCTAssertEqual(ReferenceFinder.reference(in: Self.benefitRows(value, label: label)), value, label)
            }
        }
    }

    /// Vision returned the letters at the end in Cyrillic, which looks the same.
    func testLookAlikeLettersBecomeLatin() {
        let cyrillic = "\u{410}\u{41A}\u{420}\u{422}" // АКРТ
        XCTAssertEqual(ReferenceFinder.reference(in: Self.benefitRows("1234567890-BP1234567890\(cyrillic)")), "1234567890-BP1234567890AKPT")
        XCTAssertEqual(ReferenceFinder.reference(in: Self.benefitRows("1234567890-\u{412}\u{420}1234567890ABCD")), "1234567890-BP1234567890ABCD")
        XCTAssertEqual(find("FT Reference", "FT26015\u{410}\u{412}1\u{421}"), "FT26015AB1C")
        XCTAssertNil(find("Reference", "FT26015\u{416}\u{42F}1D"), "letters without a Latin twin")
    }

    func testABenefitPayReferenceInPieces() {
        for value in ["1234567890 - BP1234567890ABCD", "1234567890–BP1234567890ABCD", "1234567890-BP 1234567890ABCD", "1234567890-BP1234567890 ABCD"] {
            XCTAssertEqual(ReferenceFinder.reference(in: Self.benefitRows(value)), "1234567890-BP1234567890ABCD", value)
        }
        XCTAssertEqual(find("Ref#  1234567890-", "BP1234567890ABCD"), "1234567890-BP1234567890ABCD")
        XCTAssertEqual(find("Ref#  1234567890-BP12345", "67890ABCD"), "1234567890-BP1234567890ABCD")
    }

    func testABenefitPayReferenceWithoutItsLabelMustBeTheOnlyOne() {
        XCTAssertNil(find("1234567890-BP1234567890ABCD", "1234567891-BP1234567890ABCD"))
        XCTAssertNil(find("Remarks", "1234567890-BP1234567890ABCD"), "typed by the sender")
        XCTAssertNil(find("Notes  1234567890-BP1234567890ABCD"))
    }

    /// The whole path on drawn receipts, light and dark.
    @MainActor func testReadsBenefitPayScreenshots() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 1125, height: 2133)
        for (index, value) in Self.benefitValues.prefix(6).enumerated() {
            let isDark = index % 2 == 1
            let grey = UIColor(white: isDark ? 0.6 : 0.5, alpha: 1)
            let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(white: isDark ? 0.09 : 0.98, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                for (line, row) in Self.benefitRows(value).enumerated() {
                    let parts = row.components(separatedBy: "  "), y = 480 + Double(line) * 136
                    (parts[0] as NSString).draw(at: CGPoint(x: 48, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 46), .foregroundColor: grey])
                    guard parts.count == 2 else { continue }
                    let text = NSAttributedString(string: parts[1], attributes: [.font: UIFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: grey])
                    text.draw(at: CGPoint(x: 1077 - text.size().width, y: y))
                }
            }
            let rows = try await ReceiptScanner.privateRows(in: picture)
            XCTAssertEqual(ReferenceFinder.reference(in: rows), value, rows.joined(separator: " | "))
        }
    }

    /// Draws the three icons, to look at them: light, dark, and the small size.
    @MainActor func testDrawsTheMethodIcons() throws {
        let row = HStack(spacing: 12) {
            ForEach(JamiyaPayment.Method.allCases, id: \.self) { PaymentMethodIcon(method: $0.record) }
            ForEach(JamiyaPayment.Method.allCases, id: \.self) { PaymentMethodIcon(method: $0.record, style: .inline) }
        }
        .padding(12)
        let sheet = VStack(spacing: 0) {
            ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                VStack(spacing: 0) {
                    row.background(Color.benah.bgSurface)
                    row.background(Color.benah.jamiyaTint)
                }
                .environment(\.colorScheme, scheme)
            }
        }
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 4
        let attachment = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
        attachment.name = "method-icons"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testNeverSomethingElse() {
        for value in ["BH29BMAG1299123456BH00", "BH29 BMAG 1299 1234 56BH 00", "39123456", "+97339123456", "97339123456", "28-12-2026",
                      "2026-12-28", "28-Dec-2026", "28/12/2026", "20261228", "28122026", "14:20", "14:20:33", "50.000", "BHD50000", "BHD 50.000",
                      "4111111111111111", "4111-1111-1111-1111", "4111 1111 1111 1111", "12345", "Successful", "0045 1200 9871"] {
            XCTAssertNil(find("Reference Number", value), value)
            XCTAssertNil(find("Reference Number: \(value)"), value)
        }
        XCTAssertNil(find("004512009871"), "no label")
        XCTAssertNil(find("Account number 004512009871"))
        XCTAssertNil(find("Refund 004512009871"))
        XCTAssertNil(find("Reference", "Account number 004512009871"))
        XCTAssertNil(find("Reference   Date", "004512009871   28 Dec 2026"))
        XCTAssertNil(ReferenceFinder.reference(in: []))
    }
}
