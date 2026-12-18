// ReceiptParser.swift
// Tasks R1–R2: turns the text lines read from a receipt photo into items with prices.
//
// 📘 Learning note: how a receipt is read
// ReceiptScanner (Apple Vision, on the phone) gives back one string per printed row, e.g.
//   "2 x Chicken shawarma      3.000"
//   "VAT 10%                   0.650"
//   "TOTAL                     7.150"
// This file only looks at that text, so it can be tested without a camera:
//   • a row ending in a price (1.500, 12.50, 0,750) is an item, unless it is a
//     total / VAT / service / payment line;
//   • VAT, tax and service lines are added up as "extras" (shared in proportion later);
//   • the TOTAL line is kept to check against the items (a warning if they differ).
// Scanning is never perfect, so the host can fix every line before sending it.

import Foundation

struct ParsedReceipt: Equatable {
    struct Line: Equatable {
        var name: String
        var price: Money
    }
    var items: [Line] = []
    /// VAT, tax, service charge.
    var extras: Money = .zero
    /// The receipt's own total, if a TOTAL line was found.
    var total: Money?
}

enum ReceiptParser {
    /// A price at the end of the row (optionally with BD/BHD/د.ب), e.g. "3.000", "BD 12.50".
    private static let pricePattern =
        "(?:^|\\s)(?:BHD|BD|د\\.ب)?\\s*(-?\\d{1,6}[.,]\\d{2,3})\\s*(?:BHD|BD|د\\.ب)?\\s*$"

    private static let totalWords = ["grand total", "net total", "total", "amount due", "to pay",
                                     "الإجمالي", "المجموع", "الاجمالي"]
    private static let subtotalWords = ["subtotal", "sub total", "sub-total", "المجموع الفرعي"]
    private static let extraWords = ["vat", "tax", "service", "ضريبة", "خدمة"]
    /// Payment and change lines, discounts and loyalty points: not things people ate.
    private static let skipWords = ["cash", "change", "card", "visa", "master", "mada", "benefit",
                                    "paid", "tender", "balance", "tip", "discount", "points",
                                    "rounding", "نقدا", "الباقي", "خصم"]

    static func parse(_ rows: [String]) -> ParsedReceipt {
        var result = ParsedReceipt()
        for raw in rows {
            let row = raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard let parts = split(row), parts.price > .zero else { continue }
            let (label, price) = parts
            let lower = label.lowercased()

            if hasWord(subtotalWords, in: lower) { continue }
            if hasWord(totalWords, in: lower) {
                // "Total incl. VAT" is still the total. The biggest total wins (some
                // receipts print a total before and after a discount).
                result.total = max(result.total ?? .zero, price)
                continue
            }
            if hasWord(extraWords, in: lower) {
                result.extras = result.extras + price
                continue
            }
            if hasWord(skipWords, in: lower) { continue }
            result.items.append(.init(name: cleanName(label), price: price))
        }
        return result
    }

    /// True when one of the words is in the label as a whole word, so "Cardamom tea" is
    /// not taken for "card", nor "Ramadan box" for "mada".
    private static func hasWord(_ words: [String], in label: String) -> Bool {
        words.contains { word in
            let pattern = "(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: word) + "(?!\\p{L})"
            return label.range(of: pattern, options: .regularExpression) != nil
        }
    }

    /// "2 x Juice  1.000" → ("2 x Juice", BHD 1.000). nil when the row has no price at the end.
    static func split(_ row: String) -> (label: String, price: Money)? {
        guard let regex = try? NSRegularExpression(pattern: pricePattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: row, range: NSRange(row.startIndex..., in: row)),
              let priceRange = Range(match.range(at: 1), in: row),
              let whole = Range(match.range, in: row) else { return nil }
        // "1,500" and "1.500" are both one dinar five hundred fils.
        let text = row[priceRange].replacingOccurrences(of: ",", with: ".")
        guard !text.hasPrefix("-"), let price = Money(text: text) else { return nil }
        let label = String(row[..<whole.lowerBound]).trimmingCharacters(in: .whitespaces)
        return (label, price)
    }

    /// Tidies the item name: drops a unit price ("@ 1.500"), dots and dashes left before the
    /// price, and keeps a quantity in front as "2 × ".
    static func cleanName(_ label: String) -> String {
        var name = label
            .replacingOccurrences(of: "@\\s*\\d+[.,]\\d+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[.\\-_:]{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        if let qty = name.range(of: "^(\\d{1,2})\\s*[xX×*]\\s*", options: .regularExpression)
            ?? name.range(of: "^(\\d{1,2})\\s+(?=\\D)", options: .regularExpression) {
            let number = name[qty].filter(\.isNumber)
            name = "\(number) × " + name[qty.upperBound...].trimmingCharacters(in: .whitespaces)
        }
        return name.isEmpty ? "Item" : name
    }
}
