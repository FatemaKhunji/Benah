// ReceiptParser.swift
// Tasks R1–R2: turns the text rows read from a receipt photo into items, VAT, service,
// discount and total.
//
// 📘 Learning note: how a receipt is read
// ReceiptScanner (Apple Vision, on the phone) gives back one string per printed row, e.g.
//   "2 x Chicken shawarma      3.000"
//   "Discount                 -0.500"
//   "VAT 10%                   0.250"
//   "TOTAL                     2.750"
// This file only looks at that text, so it can be tested without a camera:
//   1. Every row ending in a price is sorted by its words: subtotal, discount, VAT,
//      service, payment, total, or else an item (only above the subtotal / total).
//   2. An item row becomes a name, a quantity, a unit price and a line total.
//   3. `settle` does the sums. The printed total that agrees with the items is the right
//      one, and the way it agrees says if VAT was added on top or was already in the prices.
// Scanning is never perfect, so the host can fix every line before sending it.

import Foundation

struct ParsedReceipt: Equatable {
    struct Line: Equatable {
        var name: String
        var quantity = 1
        var unitPrice: Money
        /// What the receipt charges for this line.
        var total: Money
    }
    var items: [Line] = []
    var vat: Money = .zero
    /// The item prices already include VAT, so it must not be added again.
    var vatIncluded = false
    /// There is VAT, but the sums don't show whether it is in the prices: the host checks.
    var vatUncertain = false
    /// Service charge, delivery…
    var service: Money = .zero
    /// Always a positive amount to take off.
    var discount: Money = .zero
    /// The receipt's own total, if one was found.
    var total: Money?
}

enum ReceiptParser {
    // MARK: Words on receipts (English and Arabic, already "plain": see `plain`)

    private static let subtotalWords = ["subtotal", "sub total", "taxable", "المجموع الفرعي", "الخاضع للضريبة"]
    /// The final amount for sure.
    private static let finalTotalWords = ["grand total", "net total", "net amount", "total due", "amount due",
                                          "balance due", "to pay", "amount payable", "net payable",
                                          "الصافي", "المبلغ المستحق", "المطلوب", "الاجمالي النهائي"]
    private static let totalWords = ["total", "الاجمالي", "المجموع"]
    private static let vatWords = ["vat", "tax", "ضريبة", "الضريبة", "القيمة المضافة"]
    private static let serviceWords = ["service", "delivery", "packing", "packaging", "خدمة", "الخدمة", "توصيل", "التوصيل"]
    private static let discountWords = ["discount", "disc", "coupon", "voucher", "خصم", "الخصم", "تخفيض"]
    private static let roundingWords = ["rounding", "round off", "تقريب"]
    /// How it was paid, change and loyalty points: never an item and never the total.
    private static let paymentWords = ["cash", "change", "card", "visa", "master", "mastercard", "mada", "benefit",
                                       "benefitpay", "paid", "payment", "payments", "tender", "tendered", "received",
                                       "balance", "tip", "points", "saved", "نقدا", "نقدي", "الباقي", "المدفوع", "بطاقة"]
    private static let excludedWords = ["excl", "excluding", "exclusive", "before", "without", "قبل", "غير شامل", "بدون"]
    private static let includedWords = ["incl", "including", "inclusive", "included", "inc", "with", "شامل", "شاملة", "مع"]
    private static let afterWords = ["after", "بعد"]
    private static let quantityWords = ["qty", "quantity", "الكمية", "كمية", "العدد"]
    private static let nameHeaderWords = ["item", "items", "description", "commodity", "الصنف", "البيان", "العنصر"]
    private static let headerWords = quantityWords + nameHeaderWords + ["price", "amount", "amt", "السعر", "المبلغ", "اجمالي"]

    // MARK: Reading the rows

    private struct Total { let amount: Money; let isFinal: Bool; let row: Int }

    static func parse(_ rows: [String]) -> ParsedReceipt {
        var result = ParsedReceipt()
        var totals: [Total] = []
        var subtotal: Money?
        var vatSaysIncluded = false
        var discountRow = -1
        /// The header has a quantity column after the names. (A column before them needs
        /// nothing: "2 Juice" is understood by itself, and "1 Pepsi 330" stays one Pepsi 330.)
        var hasQuantityColumn = false
        /// Below the subtotal or total there are no more items (VAT tables, card slips…).
        var isBelowItems = false
        /// The row above, when it had words and no price: the name may be printed there.
        var nameAbove: String?
        /// A "1 x Angus" row just became an item: its name may carry on underneath.
        var continuing: Int?

        for (index, raw) in rows.enumerated() {
            guard let row = split(raw) else {
                let text = clean(raw)
                let words = plain(text)
                if let item = continuing, isRestOfName(text, raw: raw),
                   !(index + 1 < rows.count && split(rows[index + 1]).map { !hasLetters($0.label) } == true) {
                    result.items[item].name += " " + text
                    continue
                }
                continuing = nil
                if headerWords.filter({ hasWord([$0], in: words) }).count >= 2 {
                    if let quantityAt = position(of: quantityWords, in: words),
                       quantityAt > (position(of: nameHeaderWords, in: words) ?? words.startIndex) {
                        hasQuantityColumn = true
                    }
                    nameAbove = nil
                } else if hasLetters(text), !isBelowItems {
                    // "TABP779   4.900" with the real name on the row under it.
                    if nameAbove == nil, let last = result.items.last, isCode(last.name), index > 0,
                       split(rows[index - 1]) != nil {
                        result.items[result.items.count - 1].name = tidyName(text)
                    } else {
                        nameAbove = text
                    }
                }
                continue
            }
            continuing = nil
            let words = plain(row.label)
            let amount = Money(fils: abs(row.price.fils))
            defer { nameAbove = nil }
            guard amount > .zero else { continue }

            let saysTotal = hasWord(totalWords, in: words) || hasWord(finalTotalWords, in: words)
            let saysVat = hasWord(vatWords, in: words)

            if saysTotal && hasWord(quantityWords, in: words) && !hasWord(finalTotalWords, in: words) { // "Total Qty  14.00"
                isBelowItems = true
            } else if hasWord(subtotalWords, in: words) {
                subtotal = amount
                isBelowItems = true
            } else if hasWord(discountWords, in: words) {
                if hasWord(afterWords, in: words) {          // "Total after discount"
                    totals.append(Total(amount: amount, isFinal: true, row: index))
                    isBelowItems = true
                } else if saysTotal {                        // "Total discount" sums up the others
                    if !hasWord(excludedWords, in: words) { result.discount = amount; discountRow = index }
                } else {
                    result.discount = result.discount + amount
                    discountRow = index
                }
            } else if hasWord(finalTotalWords, in: words) {
                totals.append(Total(amount: amount, isFinal: true, row: index))
                isBelowItems = true
            } else if saysTotal && saysVat {
                if hasWord(excludedWords, in: words) {       // "Total excl. VAT"
                    subtotal = amount
                    isBelowItems = true
                } else if hasWord(includedWords, in: words) { // "Total incl. VAT"
                    totals.append(Total(amount: amount, isFinal: true, row: index))
                    isBelowItems = true
                } else if result.vat != amount {             // "Total VAT"
                    result.vat = amount
                }
            } else if saysVat {
                vatSaysIncluded = vatSaysIncluded || hasWord(includedWords, in: words)
                // Many receipts print the same VAT again in a table at the bottom.
                if result.vat != amount { result.vat = result.vat + amount }
            } else if hasWord(roundingWords, in: words) {
                if row.price < .zero { result.discount = result.discount + amount; discountRow = index }
                else { result.service = result.service + amount }
            } else if hasWord(paymentWords, in: words) {
                continue
            } else if saysTotal {
                totals.append(Total(amount: amount, isFinal: false, row: index))
                isBelowItems = true
            } else if hasWord(serviceWords, in: words) {
                result.service = result.service + amount
            } else if isBelowItems {
                continue
            } else if row.price < .zero {                    // "Promo  -1.000"
                result.discount = result.discount + amount
                discountRow = index
            } else {
                let line = item(row, hasQuantityColumn: hasQuantityColumn, nameAbove: nameAbove)
                // Numbers with no name of their own may belong to the line just added.
                if nameAbove == nil, !hasLetters(row.label), let last = result.items.last,
                   let merged = merge(line, into: last, printedQuantity: !row.numbers.isEmpty) {
                    result.items[result.items.count - 1] = merged
                    continue
                }
                result.items.append(line)
                if clean(raw).range(of: "^\\d{1,3}\\s*[xX×]\\s", options: .regularExpression) != nil {
                    continuing = result.items.count - 1
                }
            }
        }
        settle(&result, totals: totals, subtotal: subtotal, vatSaysIncluded: vatSaysIncluded, discountRow: discountRow)
        return result
    }

    /// The words under "1 x Angus": not another line, a modifier ("--") or a note ("**").
    private static func isRestOfName(_ text: String, raw: String) -> Bool {
        let outsideBrackets = text.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        return !raw.contains("--")
            && text.range(of: "^[\\p{L}(]", options: .regularExpression) != nil
            && outsideBrackets.rangeOfCharacter(from: .decimalDigits) == nil
            && !hasWord(subtotalWords + totalWords + finalTotalWords + discountWords + serviceWords + vatWords, in: plain(text))
    }

    /// Some receipts print one line in two rows: the name with the amount, then the
    /// quantity and price (or the other way round). Returns the single line, or nil when
    /// the two don't add up.
    private static func merge(_ line: ParsedReceipt.Line, into last: ParsedReceipt.Line,
                              printedQuantity: Bool) -> ParsedReceipt.Line? {
        var merged = last
        if line.total == last.total {
            if printedQuantity { merged.quantity = line.quantity; merged.unitPrice = line.unitPrice }
        } else if line.quantity > 1, line.total * line.quantity == last.total {
            merged.quantity = line.quantity
            merged.unitPrice = line.total
        } else if last.quantity > 1, last.total * last.quantity == line.total {
            merged.unitPrice = last.total // that row showed the price of one
            merged.total = line.total
        } else {
            return nil
        }
        return merged
    }

    // MARK: The sums

    /// Amounts this close are the same (receipts round VAT on each line).
    private static let tolerance = 5

    /// Finds the printed total that agrees with the items, and with it whether VAT is
    /// already in the prices.
    private static func settle(_ result: inout ParsedReceipt, totals: [Total], subtotal: Money?,
                               vatSaysIncluded: Bool, discountRow: Int) {
        let items = result.items.reduce(0) { $0 + $1.total.fils }
        let vat = result.vat.fils
        func expected(discount: Bool, vatIncluded: Bool) -> Int {
            items + result.service.fils - (discount ? result.discount.fils : 0) + (vatIncluded ? 0 : vat)
        }
        func agrees(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= tolerance }

        // A "net / grand / amount due" total first, then the one printed last.
        let ordered = totals.sorted { ($0.isFinal ? 1 : 0, $0.row) > ($1.isFinal ? 1 : 0, $1.row) }
        let vatOptions = vat == 0 ? [false] : (vatSaysIncluded ? [true, false] : [false, true])

        if items > 0 {
            for total in ordered {
                for included in vatOptions where agrees(total.amount.fils, expected(discount: true, vatIncluded: included)) {
                    result.total = total.amount
                    result.vatIncluded = included
                    return
                }
            }
            // The item prices may already be the discounted ones. Only a total printed under
            // the discount can show that: one above it is simply the total before it.
            for total in ordered where result.discount > .zero && total.row > discountRow {
                for included in vatOptions where agrees(total.amount.fils, expected(discount: false, vatIncluded: included)) {
                    result.total = total.amount
                    result.vatIncluded = included
                    result.discount = .zero
                    return
                }
            }
        }

        // Nothing agrees (a line was misread) or no total was printed: best guess, and the
        // host is asked to check.
        result.total = ordered.first?.amount
        guard vat > 0 else { return }
        if vatSaysIncluded {
            result.vatIncluded = true
        } else if let subtotal, agrees(items, subtotal.fils) || agrees(items - result.discount.fils, subtotal.fils) {
            result.vatIncluded = false
        } else if let subtotal, agrees(items, subtotal.fils + vat) {
            result.vatIncluded = true
        } else {
            if let total = result.total?.fils {
                result.vatIncluded = abs(total - expected(discount: true, vatIncluded: true))
                    < abs(total - expected(discount: true, vatIncluded: false))
            }
            result.vatUncertain = true
        }
    }

    // MARK: One row

    /// A row taken apart: the words, and the numbers printed after them.
    struct Row: Equatable {
        var label: String
        /// The amount of the row (its last price). Negative when printed as "-1.000" or "(1.000)".
        var price: Money
        /// A price printed before the last one: the unit price.
        var unitPrice: Money?
        /// Whole numbers between the words and the last price: the quantity may be one.
        var numbers: [Int] = []
        /// The quantity was written with a sign: "x3", "3 @".
        var hasQuantitySign = false
    }

    private static let pricePattern = "-?(?:\\d{1,3}(?:,\\d{3})+\\.\\d{2,3}|\\d{1,6}[.,]\\d{2,3})"

    /// Is there a price anywhere in this text? (Dates like 12.05.26 don't count.)
    static func hasPrice(_ text: String) -> Bool {
        clean(text).split(separator: " ").contains { price(String($0)) != nil }
    }

    /// "2 x Juice  1.000" → label "2 x Juice", BHD 1.000. nil when there is no price at the
    /// end. In rows with Arabic the price may also be at the start or between two names.
    static func split(_ raw: String) -> Row? {
        var tokens = clean(raw).split(separator: " ").map(String.init)
        guard let last = tokens.last else { return nil }
        if price(last) == nil {
            // "3.000 1.500 2 شاورما" and "Shawarma 2 1.500 3.000 شاورما": move the numbers to
            // the end. Only with Arabic: "1.500 each" is not an item.
            guard ReceiptRows.hasArabic(raw), let at = tokens.lastIndex(where: { price($0) != nil }) else { return nil }
            func isNumber(_ token: String) -> Bool { price(token) != nil || quantity(token) != nil }
            var start = at, end = at + 1
            while start > 0, isNumber(tokens[start - 1]) { start -= 1 }
            while end < tokens.count, isNumber(tokens[end]) { end += 1 }
            var numbers = Array(tokens[start..<end])
            tokens.removeSubrange(start..<end)
            // The amount goes last. Printed from the right, it comes first.
            let prices = numbers.compactMap(price)
            if let first = prices.first, let last = prices.last,
               start == 0 || price(numbers[numbers.count - 1]) == nil || first > last { numbers.reverse() }
            guard numbers.last.flatMap(price) != nil else { return nil }
            tokens += numbers
        }

        var prices: [Money] = []      // from the right
        var numbers: [(value: Int, text: String)] = []
        var hasSign = false
        /// Dinars have three decimals, so next to such a price "2.00" is a quantity.
        let hasDinarPrice = tokens.contains { price($0) != nil && $0.range(of: "[.,]\\d{3}$", options: .regularExpression) != nil }
        while let token = tokens.last {
            if hasDinarPrice, token.range(of: "^[1-9]\\d{0,2}\\.00$", options: .regularExpression) != nil,
               let value = Int(token.dropLast(3)) {
                numbers.append((value, token))
            } else if let value = price(token) {
                prices.append(value)
            } else if let value = quantity(token) {
                numbers.append((value, token))
                if token.contains(where: { "xX×*@".contains($0) }) { hasSign = true }
            } else if ["x", "X", "×", "*", "@", "="].contains(token) {
                // "2 x Juice": this x belongs to the quantity in front, not to the end.
                hasSign = true
            } else {
                break
            }
            tokens.removeLast()
        }
        guard let amount = prices.first else { return nil }
        return Row(label: tokens.joined(separator: " "), price: amount,
                   unitPrice: prices.count > 1 ? prices.last : nil,
                   numbers: numbers.map(\.value).reversed(), hasQuantitySign: hasSign)
    }

    /// A bigger number without an "x" is a size, like the 330 of "Pepsi 330".
    private static let mostWithoutSign = 99

    /// Works out the quantity and unit price of an item row.
    private static func item(_ row: Row, hasQuantityColumn: Bool, nameAbove: String?) -> ParsedReceipt.Line {
        var numbers = row.numbers
        // "1.00" in the quantity column read without its dot. Other hundreds only when the
        // unit price proves it: "Pepsi 300" is a size.
        if hasQuantityColumn, let last = numbers.last, last >= 100, last % 100 == 0,
           last == 100 || row.unitPrice.map({ $0 * (last / 100) == row.price }) == true {
            numbers[numbers.count - 1] = last / 100
        }
        var quantity: Int?
        if let unit = row.unitPrice, unit > .zero {
            if let index = numbers.lastIndex(where: { isSame(unit * $0, row.price, count: $0) }) {
                quantity = numbers.remove(at: index)
            } else if let last = numbers.last, last <= mostWithoutSign {
                quantity = numbers.removeLast()
            } else if row.price.fils % unit.fils == 0, (2...99).contains(row.price.fils / unit.fils) {
                quantity = row.price.fils / unit.fils
            }
        } else if let last = numbers.last, row.hasQuantitySign || (last <= mostWithoutSign && (hasQuantityColumn || row.label.isEmpty)) {
            quantity = numbers.removeLast()
        }
        // What wasn't the quantity is part of the name: "Combo 3", "Pepsi 330".
        var name = ([row.label] + numbers.map(String.init)).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        if !hasLetters(name), let above = nameAbove { name = above }

        // A number in front: "2 x Juice", "2 Juice". With the quantity already known from
        // its own column, it is only the line number.
        if plain(name).hasPrefix("7 up") {
            // A drink, not seven of them.
        } else if let front = name.range(of: "^\\d{1,3}\\s*[xX×*]\\s*(?=\\S)|^\\d{1,2}\\s+(?=\\D)", options: .regularExpression) {
            let number = Int(name[front].filter(\.isNumber))
            name = String(name[front.upperBound...])
            // With a quantity column, a bare number in front is only the line's number.
            if !hasQuantityColumn || name[front].contains(where: { "xX×*".contains($0) }) {
                quantity = quantity ?? number
            }
        }
        if !hasLetters(name) { name = "" }

        let count = max(1, quantity ?? 1)
        let unit: Money
        if let printed = row.unitPrice, isSame(printed * count, row.price, count: count) {
            unit = printed
        } else {
            unit = Money(fils: row.price.fils / count)
        }
        return .init(name: tidyName(name), quantity: count, unitPrice: unit, total: row.price)
    }

    /// 3 × 0.333 and 1.000 are the same line: each unit may be rounded by a fils.
    private static func isSame(_ a: Money, _ b: Money, count: Int) -> Bool {
        abs(a.fils - b.fils) <= count - 1
    }

    // MARK: Text helpers

    private static func price(_ token: String) -> Money? {
        guard token.range(of: "^\(pricePattern)$", options: .regularExpression) != nil else { return nil }
        let isNegative = token.hasPrefix("-")
        var digits = isNegative ? String(token.dropFirst()) : token
        // "1,234.500" has thousands; "1,500" and "1.500" are both one dinar five hundred fils.
        if digits.contains(".") { digits = digits.replacingOccurrences(of: ",", with: "") }
        guard let money = Money(text: digits) else { return nil }
        return isNegative ? Money(fils: -money.fils) : money
    }

    /// "2", "x2", "2x", "2@" → 2.
    private static func quantity(_ token: String) -> Int? {
        guard token.range(of: "^[xX×*@]?\\d{1,3}[xX×*@]?$", options: .regularExpression) != nil,
              let value = Int(token.filter(\.isNumber)), value > 0 else { return nil }
        return value
    }

    /// Latin digits, no currency, one space between words, and one way to write a minus.
    static func clean(_ raw: String) -> String {
        var text = ""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669: text += String(scalar.value - 0x0660)  // ٠١٢…
            case 0x06F0...0x06F9: text += String(scalar.value - 0x06F0)
            case 0x066B: text += "."                                     // ٫ decimal mark
            case 0x066C: text += ","                                     // ٬ thousands
            case 0x066A: text += "%"
            case 0x2212, 0x2013, 0x2014: text += "-"
            case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069, 0x0640: break // direction marks, ـ
            default: text.unicodeScalars.append(scalar)
            }
        }
        let steps: [(String, String)] = [
            ("(?i)(?<=BHD|BD)\\s?O(?=[.,\\s]?\\d)", "0"),                     // "BHDO.160"
            ("(?<!\\S)0 (?=\\d{3}(?!\\S))", "0."),                           // "0 800": a faint dot
            ("(?i)(?<!\\p{L})(?:BHD|BD|B\\.D\\.?|د\\s?\\.\\s?ب\\.?)(?!\\p{L})", " "),
            ("[._\\-]{2,}", " "),                                        // "Juice ...... 1.000"
            ("(?<![\\d.,])\\d{8,14}(?![\\d.,])", " "),                      // barcodes
            ("\\(\\s*(\\d+[.,]\\d{2,3})\\s*\\)", " -$1 "),               // (1.000)
            ("(\\d[.,]\\d{2,3})\\s*-(?=\\s|$)", "$1-"),
            ("(?<!\\S)(\\d+[.,]\\d{2,3})-(?!\\S)", "-$1"),               // 1.000-
            ("@(?=\\d)", "@ "),
            ("(\\d[.,]\\d{2,3})[*#](?!\\S)", "$1"),
            ("\\s+", " "),
        ]
        for (pattern, replacement) in steps {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// For comparing words: lowercase, no punctuation, and one spelling of the Arabic alef.
    private static func plain(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
            .replacingOccurrences(of: "[\\u064B-\\u0652]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}%]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// True when one of the words is in the text as a whole word, so "Cardamom tea" is
    /// not taken for "card", nor "Ramadan box" for "mada".
    private static func hasWord(_ words: [String], in text: String) -> Bool {
        words.contains { word in
            let pattern = "(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: word) + "(?!\\p{L})"
            return text.range(of: pattern, options: .regularExpression) != nil
        }
    }

    /// Where the first of these words is in the text.
    private static func position(of words: [String], in text: String) -> String.Index? {
        words.compactMap { hasWord([$0], in: text) ? text.range(of: $0)?.lowerBound : nil }.min()
    }

    private static func hasLetters(_ text: String) -> Bool {
        text.range(of: "\\p{L}{2,}", options: .regularExpression) != nil
    }

    /// A product code such as "TABP779", not a name.
    private static func isCode(_ name: String) -> Bool {
        name.range(of: "^(?=.*\\d)[A-Z0-9/\\-]{5,}$", options: .regularExpression) != nil
    }

    private static func tidyName(_ text: String) -> String {
        let name = text.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".,:;-_*#|/")))
        return name.isEmpty ? "Item" : name
    }
}
