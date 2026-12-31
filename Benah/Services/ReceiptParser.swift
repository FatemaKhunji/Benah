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
    /// The lines, VAT, service and discount add up to a printed total: read correctly.
    var addsUp = false
}

enum ReceiptParser {
    // MARK: Words on receipts (English and Arabic, already "plain": see `plain`)

    // Spelling doesn't matter here (الاجمالى / الإجمالي, الكميه / الكمية): see `words`.
    private static let subtotalWords = words("subtotal", "sub total", "item sales", "item total", "items total", "itemtotal", "taxable", "nett sales", "gross amount", "gross amt", "gross sales", "gross", "net sales", "order value", "bill value", "basket value", "المجموع الفرعي", "الخاضع للضريبة")
    /// The final amount for sure.
    private static let finalTotalWords = words("grand total", "net total", "net amount", "net amt", "nett amount", "nett total", "total due", "amount due", "due", "final total",
                                               "balance due", "to pay", "amount payable", "net payable", "bill amount", "invoice amount", "payable", "you pay", "to be paid", "المبلغ الكلي", "الصافي",
                                               "المبلغ المستحق", "القيمة المستحقة", "المطلوب", "الاجمالي النهائي", "قيمة الطلب")
    private static let totalWords = words("total", "totale", "tot", "ttl", "tl", "الاجمالي", "اجمالي", "المجموع")
    private static let vatWords = words("vat", "gst", "sst", "tax", "salestax", "taxes", "taxed", "ضريبة", "الضريبة", "الضرائب", "القيمة المضافة")
    private static let serviceWords = words("service", "servicefee", "gratuity", "grat", "delivery", "shipping", "packing", "packaging", "h d", "serv", "svc", "serv chg", "srv chg", "chg", "fee", "fees", "charge", "charges", "رسوم",
                                            "خدمة", "الخدمة", "توصيل", "التوصيل")
    private static let discountWords = words("discount", "disc", "coupon", "voucher", "خصم", "الخصم", "الخصومات", "تخفيض")
    private static let roundingWords = words("rounding", "round off", "round adj", "تقريب")
    /// "Food  15.545", "Beverage  1.727" above the VAT: what the items of one kind cost together.
    private static let categoryWords = words("food", "foods", "beverage", "beverages", "drinks", "food total", "beverage total", "total food", "total beverage",
                                             "مأكولات", "المأكولات", "مشروبات", "المشروبات")
    /// How it was paid, change and loyalty points: never an item and never the total.
    private static let paymentWords = words("cash", "change", "card", "cards", "creditcard", "visa", "master", "mastercard", "mada",
                                            "benefit", "benefitpay", "eazypay", "easypay", "applepay", "apple pay", "amex", "debit", "bank", "instapay", "knet", "paid", "pay", "payment", "payments", "tender", "tendered", "received", "accepted",
                                            "balance", "tip", "points", "saved", "نقدا", "نقدي", "النقدية", "كاش", "الكاش", "فيزا",
                                            "الباقي", "باقي", "المتبقي", "متبقي", "المدفوع", "مدفوع", "مسدد", "صرافة", "الاجل",
                                            "الدفع", "بطاقة", "كارت")
    private static let excludedWords = words("excl", "excluding", "exclusive", "before", "without", "قبل", "غير شامل", "بدون")
    private static let includedWords = words("incl", "include", "includes", "including", "inclusive", "included", "inc", "with", "شامل", "شاملة", "تشمل", "يشمل", "مع")
    private static let amountWords = words("amount", "amt", "price", "prices", "value", "sales", "المبلغ", "مبلغ", "السعر", "الاسعار", "القيمة")
    /// Discounts too, but only under the items: "Promo meal" is something to eat.
    private static let promotionWords = words("promo", "promotion", "offer", "offe", "offei", "offel", "loyalty", "reward", "rewards", "عرض")
    /// "Total paid" is the total, unless a plain "Total" is there too.
    private static let paidWords = words("paid", "payment", "payments", "accepted", "المدفوع", "مدفوع", "الدفع", "المسدد")
    /// "Change due  21.500" isn't what is due.
    private static let changeWords = words("change", "الباقي", "باقي")
    /// "Previous due  0.97": owed from another day, so a line of this bill and not its total.
    private static let previousWords = words("previous", "السابق")
    /// "Time: 14.58".
    private static let clockWords = words("time", "date", "الوقت", "التاريخ")
    private static let tipWords = words("tip", "tips", "بقشيش")
    /// "Delivery  ~~0.590~~  Free".
    private static let freeWords = words("free", "مجانا", "مجاني")
    /// "Total 0% supplies  9.570": only a part of the bill, by VAT rate.
    private static let rateWords = words("supplies", "supply", "zero rated", "standard rated")
    /// How much was saved in total: already counted in the discount.
    private static let savingsWords = words("off applied", "savings", "you save", "you saved", "وفرت")
    /// Buttons in a screenshot of a delivery app.
    private static let buttonWords = words("see less", "see more", "see all", "show less", "show more", "show all", "view less",
                                           "view more", "view all", "hide", "got it", "copy", "reorder", "عرض اقل", "عرض المزيد")
    private static let afterWords = words("after", "بعد")
    private static let quantityWords = words("qty", "qnt", "quantity", "الكمية", "كمية", "العدد", "عدد")
    /// "Total items 10": how many, not how much.
    private static let countWords = words("items", "qty", "qnt", "quantity", "عدد", "العدد", "الكمية", "كمية")
    private static let nameHeaderWords = words("item", "items", "description", "commodity", "product",
                                               "الصنف", "صنف", "البيان", "العنصر", "الاسم", "اسم")
    private static let priceHeaderWords = words("price", "السعر", "سعر")
    private static let headerWords = quantityWords + nameHeaderWords + priceHeaderWords
        + words("amount", "amt", "total", "value", "المبلغ", "القيمة", "قيمة", "الاجمالي", "اجمالي", "الوحدة", "وحدة")
    /// Sold by the piece or by weight: "each 2", "kg 0.548". Not a name.
    private static let unitWords = words("each", "ea", "kg", "g", "gm", "pc", "pcs", "pac", "piece", "pieces", "unit", "units", "nos", "pkt", "btl", "ltr", "حبة", "جرام", "كيلو", "كجم", "قطعة", "علبة")
    /// "Line Amt.  1  0.300  0.300" under the name: the numbers of the item above.
    private static let lineAmountWords = words("line amt", "line amount", "line total")
    private static let summaryWords = subtotalWords + finalTotalWords + totalWords + vatWords + serviceWords
        + discountWords + roundingWords + paymentWords

    /// A row of the totals part ("المطلوب", "VAT"), not an item.
    static func isSummary(_ text: String) -> Bool { hasWord(summaryWords, in: respelled(plain(clean(text)))) }

    /// For the direction of a table: which column is this header?
    static func isNameHeader(_ text: String) -> Bool { hasWord(nameHeaderWords, in: plain(text)) }
    static func isAmountHeader(_ text: String) -> Bool {
        !isNameHeader(text) && hasWord(priceHeaderWords + words("total", "amount", "القيمة", "قيمة", "الاجمالي", "اجمالي"), in: plain(text))
    }

    // MARK: Reading the rows

    private struct Total {
        let amount: Money
        let isFinal: Bool
        let row: Int
        /// "Total after discount": final only when no VAT comes after it.
        var isBeforeVat = false
    }

    /// An amount whose words mean nothing to this app, and its row.
    private struct Amount {
        let amount: Money
        let row: Int
    }

    /// Reads the rows the usual way first, where an amount always has decimals. When that
    /// doesn't add up, whole amounts ("Latte  1  45  45") are tried too, and kept only if
    /// they do better: a bare 45 is often a table, a size or a street number.
    static func parse(_ rows: [String]) -> ParsedReceipt {
        // "Line Amt.  1  1.800  1.800  8": the 8 is the tax group B.
        let rows = writingQuantities(rows.flatMap(separatingPairs)).map {
            $0.replacingOccurrences(of: "(?i)^(\\s*[li1][il1]ne\\s+am.*[.,]\\d{3})\\s+\\S\\s*$", with: "$1", options: .regularExpression)
        }
        return readSlips(rows) ?? readBest(rows)
    }

    private static func readBest(_ rows: [String]) -> ParsedReceipt {
        let usual = read(rows, wholeAmounts: false)
        if usual.addsUp { return usual }
        // "4x Classic Meal  2.850", where 2.850 is the price of one.
        let each = read(rows, wholeAmounts: false, pricesAreForOne: true)
        if each.addsUp { return each }
        let whole = read(rows, wholeAmounts: true)
        // Dinars always have decimals: there a whole amount is a misread one ("3. 255").
        if hasDinars(rows), !whole.addsUp { return usual }
        return score(whole) > score(usual) ? whole : usual
    }

    /// Two slips in one photo ("New items added"), each with its own header and total: one bill.
    /// nil when there is only one, or when one has no lines or no total.
    private static func readSlips(_ rows: [String]) -> ParsedReceipt? {
        var slips: [[String]] = [[]]
        var hasTotal = false
        /// The amounts of this slip, and the row of the last one.
        var amounts: [Money] = [], lastRow = 0
        for row in rows {
            let words = respelled(plain(clean(row)))
            if let price = split(row)?.price {
                if hasWord(totalWords, in: words) { hasTotal = true }
                amounts.append(price)
                lastRow = slips[slips.count - 1].count
            } else if isTableHeader(words) {
                // "Rotal : 2.900": as much as everything above it.
                if !hasTotal, amounts.count > 1, let last = amounts.last, last == amounts.dropLast().reduce(.zero, +) {
                    slips[slips.count - 1][lastRow] = "Total  \(last.plainText)"
                    hasTotal = true
                }
                if hasTotal { slips.append([]) }
                hasTotal = false
                amounts = []
            }
            slips[slips.count - 1].append(row)
        }
        guard slips.count > 1, hasTotal else { return nil }
        var receipts: [ParsedReceipt] = []
        for receipt in slips.map(readBest) {
            guard receipt.total != nil, !receipt.items.isEmpty else { return nil }
            if !receipts.contains(receipt) { receipts.append(receipt) } // a copy of the same slip
        }
        var bill = receipts[0]
        for next in receipts.dropFirst() {
            guard bill.vat == .zero || next.vat == .zero || bill.vatIncluded == next.vatIncluded else { return nil }
            bill.vatIncluded = bill.vatIncluded || next.vatIncluded
            bill.items += next.items
            bill.vat = bill.vat + next.vat
            bill.service = bill.service + next.service
            bill.discount = bill.discount + next.discount
            bill.total = (bill.total ?? .zero) + (next.total ?? .zero)
            bill.addsUp = bill.addsUp && next.addsUp
        }
        return bill
    }

    /// "Qty  Description  Value".
    private static func isTableHeader(_ words: String) -> Bool {
        // "Total items :" isn't a header.
        words.last?.isNumber != true && !(words.hasPrefix("total ") && words.split(separator: " ").count == 2)
            && headerWords.filter { hasWord([$0], in: words) }.count >= 2
            && hasWord(nameHeaderWords + quantityWords + priceHeaderWords, in: words)
    }

    /// Most amounts have three decimals. ("Sold QTY: 4.000" alone doesn't make it dinars.)
    private static func hasDinars(_ rows: [String]) -> Bool {
        func count(_ decimals: Int) -> Int {
            rows.filter { $0.range(of: "(?<![\\d.,])\\d{1,6}[.,]\\d{\(decimals)}(?![\\d.,])", options: .regularExpression) != nil }.count
        }
        let three = count(3)
        return three > 0 && three >= count(2)
    }

    /// How much of a receipt was understood; to choose between two readings of one photo.
    static func score(_ receipt: ParsedReceipt) -> Int {
        if receipt.addsUp { return 1000 + receipt.items.count }
        if receipt.total != nil { return receipt.items.isEmpty ? 1 : 500 }
        return receipt.items.isEmpty ? 0 : 2
    }

    private static func read(_ rows: [String], wholeAmounts: Bool, pricesAreForOne: Bool = false) -> ParsedReceipt {
        var result = ParsedReceipt()
        /// Under the header of the table.
        var isInTable = false
        /// The header prints the price before the quantity.
        var priceComesFirst = false
        /// The header has the quantity in front of the names.
        var quantityIsInFront = false
        var totals: [Total] = []
        var subtotal: Money?
        var vatSaysIncluded = false
        var discountRow = -1
        /// Service, delivery… one by one: one of them may turn out not to be charged.
        var services: [Money] = []
        /// Below the items, with words this app doesn't know: a fee, or a total by another name.
        var unknown: [Amount] = []
        var payments: [Money] = []
        /// "Total paid": what was charged, or the cash that was given.
        var paidTotals: [Total] = []
        /// The row of each item.
        var itemRows: [Int] = []
        /// The header has a quantity column after the names. (A column before them needs
        /// nothing: "2 Juice" is understood by itself, and "1 Pepsi 330" stays one Pepsi 330.)
        var hasQuantityColumn = false
        /// Below the subtotal or total there are no more items (VAT tables, card slips…).
        var isBelowItems = false
        /// The row above, when it had words and no price: the name may be printed there.
        var nameAbove: String?
        /// All the rows of words since the last amount, gap or header: a long name is on several.
        var wordsAbove: [String] = []
        /// For each item that had its name beside its price: the words above it. nil when the
        /// name came from elsewhere, or a "1 PCS x 1.727" row has already closed the item.
        var openItems: [[String]?] = []
        /// A gap or header was seen: the words above the first item aren't the shop's address.
        var isPastAddress = false
        let nameWidth = widestName(rows)
        /// Items start with how many: a row of words without a number carries on the name above it.
        let quantitiesComeFirst = startMostlyWithQuantity(rows)
        /// Items, and the discount, up to the last "Line Amt." row.
        var closedItems = 0, closedDiscount = Money.zero
        /// "Total excl. VAT" under a subtotal that has the VAT in it.
        var beforeVat: Money?
        /// Every amount, in the order it was printed.
        var printed: [Amount] = []
        /// "Change  0.00": exactly the total was paid.
        var hasNoChange = false
        /// "TOTAL  63400": the dot was lost.
        var totalsWithoutDot: [(digits: Int, row: Int)] = []
        /// Fees whose amount couldn't be read ("Delivery fee  0.8 C").
        var unreadFees = 0
        /// A "1 x Angus" row just became an item: its name may carry on underneath.
        var continuing: Int?
        /// "2X  1.900" printed above "Iced tea  3.800".
        var quantityAhead: (count: Int, price: Money)?
        var changeGiven: Money?
        /// As printed; the sign is easily lost, so both are tried.
        var rounding: Money = .zero

        /// "1 FROZEN YOGURT  0.800" with "ORIGINAL (S)" under it. "Burger" with "cheese" under it, or
        /// "Falafel (T)" with "bread", is a whole name with something added.
        func nextWordDidNotFit(_ name: String, below index: Int) -> Bool {
            guard index + 1 < rows.count, !name.hasSuffix(")") else { return false }
            let word = clean(rows[index + 1]).prefix { $0 != " " }
            return (name.count + 1 + word.count) * 100 >= nameWidth * 85
        }

        for (index, raw) in rows.enumerated() {
            let raw = wholeAmounts ? writingDecimals(raw, isInTable: isInTable && !isBelowItems) : raw
            guard var row = split(raw) else {
                let text = clean(raw)
                if let digits = text.range(of: "\\d{3,7}$", options: .regularExpression), !text.contains(":"),
                   ["total", "grand total", "total amount", "net total"].contains(respelled(plain(String(text[..<digits.lowerBound])))) {
                    totalsWithoutDot.append((Int(text[digits]) ?? 0, index))
                }
                if raw.isEmpty { wordsAbove = []; isPastAddress = true; continuing = nil; continue } // a gap on the paper
                let words = plain(text)
                if hasWord(buttonWords, in: words) || isWeight(text) { continuing = nil; continue }
                if isBelowItems, hasWord(serviceWords, in: words), !hasWord(promotionWords, in: words),
                   text.contains(where: \.isNumber) { unreadFees += 1 }
                // "Prices are inclusive of VAT"
                if hasWord(vatWords, in: words), hasWord(includedWords, in: words), !hasWord(excludedWords + totalWords, in: words) {
                    vatSaysIncluded = true
                }
                if let item = continuing, isRestOfName(text, raw: raw),
                   !(index + 1 < rows.count && split(rows[index + 1]).map { !hasLetters($0.label) } == true) {
                    result.items[item].name += " " + text
                    continue
                }
                continuing = nil
                if isTableHeader(words) {
                    // What came before the table (order number, how it was paid) isn't an item.
                    if hasWord(nameHeaderWords, in: words), !isBelowItems, !isInTable { // a second page prints it again
                        result.items = []; itemRows = []; openItems = [] }
                    isInTable = true
                    isPastAddress = true
                    if let priceAt = position(of: priceHeaderWords, in: words), let quantityAt = position(of: quantityWords, in: words) {
                        priceComesFirst = priceAt < quantityAt
                    }
                    if let quantityAt = position(of: quantityWords, in: words), let nameAt = position(of: nameHeaderWords, in: words) {
                        quantityIsInFront = quantityAt < nameAt
                    }
                    if let quantityAt = position(of: quantityWords, in: words),
                       quantityAt > (position(of: nameHeaderWords, in: words) ?? words.startIndex) {
                        hasQuantityColumn = true
                    }
                    nameAbove = nil
                    wordsAbove = []
                } else if hasLetters(text), !isBelowItems || isSummary(text) {
                    // "TABP779   4.900" with the real name on the row under it.
                    if nameAbove == nil, let last = result.items.last, isCode(last.name), index > 0,
                       split(rows[index - 1]) != nil {
                        result.items[result.items.count - 1].name = tidyName(text)
                    } else {
                        // "CR Number : 66533" and "Tel :- 12345678" aren't names.
                        if raw.range(of: ":[\\s-]*\\d{4,}\\s*$", options: .regularExpression) != nil { nameAbove = nil; wordsAbove = []; continue }
                        nameAbove = text
                        if isSummary(text) { wordsAbove = [] } else { wordsAbove.append(text) }
                    }
                }
                continue
            }
            continuing = nil
            defer { wordsAbove = [] }
            // "1  3XL  720.00": a size, with the name on the row above.
            if nameAbove.map({ hasLetters($0) && !isSummary($0) }) == true,
               let size = row.label.range(of: "^(?:\\d{1,2}\\s+)?(?:\\d?X{0,3}L|X{0,3}S|M)$", options: .regularExpression) {
                if let count = Int(row.label[size].prefix(while: \.isNumber)), row.label.contains(" ") { row.numbers.insert(count, at: 0) }
                row.label = ""
            }
            if isLineAmount(row.label) {
                row.label = ""
                // What the item above really costs, after its own discount.
                if !isBelowItems, result.items.count > closedItems, row.price > .zero, let last = result.items.last {
                    let line = item(row, hasQuantityColumn: true, priceComesFirst: priceComesFirst, quantityIsInFront: false, nameAbove: nil)
                    result.items[result.items.count - 1] = .init(name: last.name, quantity: line.quantity, unitPrice: line.unitPrice, total: line.total)
                    if last.total != line.total { result.discount = closedDiscount }
                    closedItems = result.items.count
                    closedDiscount = result.discount
                    continue
                }
                closedItems = result.items.count + 1
            }
            // "FINAL TOTAL" with the amount on the row under it.
            // (Two amounts beside each other are a row of a VAT table.)
            if !hasLetters(row.label), row.unitPrice == nil, let above = nameAbove, isSummary(above) { row.label = above }
            // "1 ROASTED TOMATO &" with "MASCARPONE PENNE  6.545" under it.
            if !isBelowItems, hasLetters(row.label), !isSummary(row.label), !startsWithQuantity(row.label) {
                let start = startOfName(above: row.label, in: wordsAbove, width: nameWidth, needsQuantity: true)
                row.label = joined(start + [row.label])
                wordsAbove.removeLast(start.count)
            }
            let words = respelled(plain(row.label))
            let amount = Money(fils: abs(row.price.fils))
            defer { nameAbove = nil }
            guard amount > .zero else {
                if hasWord(changeWords, in: words) { hasNoChange = true }
                continue
            }
            printed.append(Amount(amount: amount, row: index))

            let saysTotal = !hasWord(previousWords, in: words) && (hasWord(totalWords, in: words) || hasWord(finalTotalWords, in: words))
            let saysVat = hasWord(vatWords, in: words)
            // "Amount Inc. VAT" is a total; "VAT amount" and "VAT included" are the VAT.
            let saysAmountWithVat = saysVat && isInOrder([amountWords, includedWords, vatWords], in: words)
            // No words, and exactly what the lines so far add up to: the total.
            let isBareTotal = !hasLetters(row.label) && nameAbove == nil && result.items.count > 1
                && agrees(result.items.reduce(0) { $0 + $1.total.fils }, amount.fils)

            if words.contains("of items") { // "Number of Items:  3.173", with the kilos in it
                isBelowItems = true
            } else if hasWord(rateWords, in: words), saysTotal || saysVat {
                isBelowItems = true
            } else if hasWord(savingsWords, in: words) {
                vatSaysIncluded = vatSaysIncluded || (saysVat && hasWord(includedWords, in: words))
            } else if saysTotal && hasWord(quantityWords, in: words) && !hasWord(finalTotalWords, in: words) { // "Total Qty  14.00"
                isBelowItems = true
            } else if hasWord(subtotalWords, in: words) || quantityWords.contains(words) { // "Qty  8  19.20"
                subtotal = amount
                isBelowItems = true
            } else if hasWord(discountWords, in: words) {
                if hasWord(afterWords, in: words) {          // "Total after discount"
                    totals.append(Total(amount: amount, isFinal: true, row: index, isBeforeVat: true))
                    isBelowItems = true
                } else if saysTotal {                        // "Total discount" sums up the others
                    if !hasWord(excludedWords, in: words) {
                        result.discount = amount
                        if discountRow < 0 { discountRow = index } // often repeated under the total
                    }
                } else {
                    result.discount = result.discount + amount
                    discountRow = index
                }
            } else if clockWords.contains(words) {
                continue
            } else if hasWord(finalTotalWords, in: words), !hasWord(changeWords + previousWords, in: words),
                      !(saysVat && words.contains("payable") && !hasWord(totalWords + includedWords, in: words)) { // "GST payable" is the VAT
                totals.append(Total(amount: amount, isFinal: true, row: index, isBeforeVat: hasWord(["bill"], in: words)))
                isBelowItems = true
            } else if saysVat && hasWord(excludedWords, in: words) { // "Total excl. VAT", "Amount Excl. VAT"
                if let subtotal, subtotal > amount, subtotal == result.items.reduce(.zero, { $0 + $1.total }) { beforeVat = amount } else { subtotal = amount }
                isBelowItems = true
            } else if saysAmountWithVat {
                totals.append(Total(amount: amount, isFinal: true, row: index))
                isBelowItems = true
            } else if saysTotal && saysVat {
                // "Total incl. VAT". Much too big for the VAT itself: "incl." was misread.
                let items = result.items.reduce(0) { $0 + $1.total.fils }
                if hasWord(includedWords, in: words) || (items > 0 && amount.fils * 3 > items) {
                    totals.append(Total(amount: amount, isFinal: true, row: index))
                    isBelowItems = true
                } else if result.vat != amount {             // "Total VAT"
                    result.vat = amount
                }
            } else if saysVat {
                vatSaysIncluded = vatSaysIncluded || hasWord(includedWords, in: words)
                totals = totals.map { $0.isBeforeVat ? Total(amount: $0.amount, isFinal: false, row: $0.row) : $0 }
                // Many receipts print the same VAT again in a table at the bottom. An amount this
                // big beside the word is what was taxed, not the tax.
                let items = result.items.reduce(0) { $0 + $1.total.fils }
                if result.vat != amount, items == 0 || amount.fils * 3 < items { result.vat = result.vat + amount }
            } else if hasWord(roundingWords, in: words) {
                // "Rounding  42.350" is the total after rounding.
                if amount.fils <= mostRounding { rounding = row.price }
                else { totals.append(Total(amount: amount, isFinal: true, row: index)) }
                isBelowItems = true
            } else if hasWord(paymentWords, in: words) {
                if saysTotal, hasWord(paidWords, in: words) {
                    paidTotals.append(Total(amount: amount, isFinal: false, row: index))
                    isBelowItems = true
                }
                if hasWord(changeWords, in: words) { changeGiven = amount }
                if hasWord(tipWords, in: words) { unknown.append(Amount(amount: amount, row: index)) } else { payments.append(amount) }
            } else if saysTotal || (isBareTotal && !isBelowItems) {
                // Several amounts under the total: the last row of the VAT table.
                if row.unitPrice != nil, isBelowItems, !totals.isEmpty { continue }
                // The total above, rounded: this is what was charged.
                let isRounded = rounding != .zero && totals.last.map { abs($0.amount.fils - amount.fils) == abs(rounding.fils) } == true
                totals.append(Total(amount: amount, isFinal: isRounded, row: index))
                isBelowItems = true
            } else if isBelowItems, hasWord(serviceWords, in: words), hasWord(promotionWords, in: words) { // "Delivery fee offer"
                result.discount = result.discount + amount
                discountRow = index
            } else if hasWord(serviceWords, in: words) {
                if !hasWord(freeWords, in: words) { services.append(amount) }
            } else if isBelowItems {
                // The total with its word lost: exactly what the lines (and VAT) add up to.
                let items = result.items.reduce(Money.zero) { $0 + $1.total }
                if !hasLetters(row.label), row.unitPrice == nil, let total = totals.last?.amount, rounding != .zero,
                   amount == total + rounding || amount == total - rounding {
                    totals.append(Total(amount: amount, isFinal: true, row: index)) // what is left after rounding
                    continue
                }
                if !hasLetters(row.label), row.unitPrice == nil, totals.isEmpty, items > .zero,
                   amount == items || (result.vat > .zero && subtotal.map { $0 + result.vat == amount } == true) {
                    totals.append(Total(amount: amount, isFinal: false, row: index))
                    continue
                }
                // Two amounts beside each other are a row of a VAT table.
                guard hasLetters(row.label), row.unitPrice == nil else { continue }
                if row.price < .zero || row.label.hasSuffix("-") || hasWord(promotionWords, in: words) {
                    result.discount = result.discount + amount
                    discountRow = index
                } else {
                    unknown.append(Amount(amount: amount, row: index))
                }
            } else if row.price < .zero || row.label.hasSuffix(" -") { // "Promo  -1.000"
                result.discount = result.discount + amount
                discountRow = index
            } else if !hasLetters(row.label), let above = nameAbove, hasWord(vatWords, in: plain(above)) {
                continue // the first row of a VAT table
            } else {
                let hasOwnName = hasLetters(row.label)
                // "1 KO NABE INANIWA  24.00" with "UDON @ 24.00" under it: still the same item.
                if hasOwnName, row.hasQuantitySign, row.numbers.isEmpty, row.unitPrice == nil, wordsAbove.isEmpty,
                   let last = result.items.last, let lastRow = itemRows.last, lastRow == index - 1, row.price == last.unitPrice,
                   startsWithQuantity(clean(rows[lastRow])), !startsWithQuantity(clean(raw)) {
                    result.items[result.items.count - 1].name = tidyName(joined([last.name, row.label]))
                    continue
                }
                if hasOwnName, let ahead = quantityAhead { row.numbers = [ahead.count]; row.unitPrice = ahead.price }
                quantityAhead = nil
                // (Its name may be printed twice, in Arabic without a price first.)
                if !hasOwnName, row.hasQuantitySign, row.unitPrice == nil, let count = row.numbers.last,
                   let next = rows[(index + 1)...].prefix(3).lazy.compactMap(split).first, hasLetters(next.label) || count == 1, !isSummary(next.label),
                   next.unitPrice == nil, next.price == row.price * count,
                   count > 1 && next.numbers.isEmpty && split(rows[index + 1]) != nil || wordsAbove.isEmpty && split(rows[index + 1]) == nil && next.numbers.last != count {
                    quantityAhead = (count, row.price)
                    continue
                }
                var name = nameAbove
                if !hasOwnName, let last = nameAbove, wordsAbove.last == last {
                    name = joined(startOfName(above: last, in: wordsAbove.dropLast(), width: nameWidth,
                                              needsQuantity: result.items.isEmpty && !isPastAddress) + [last])
                }
                var line = item(row, hasQuantityColumn: hasQuantityColumn, priceComesFirst: priceComesFirst,
                                quantityIsInFront: quantityIsInFront, nameAbove: name)
                // "1 PCS x 1.727" at the end of an item whose name and price came before it: every
                // row in between is the rest of the name.
                if !hasOwnName, row.hasQuantitySign, row.unitPrice == nil, let above = openItems.last ?? nil,
                   nameAbove == nil || (nameAbove == wordsAbove.last && wordsAbove.count <= 4), !wordsAbove.contains(where: startsWithQuantity),
                   let last = result.items.last,
                   var closed = row.weight.map({ abs($0 * row.price.fils / 1000 - last.total.fils) <= roundedBy ? last : nil })
                    ?? merge(line, into: last, printedQuantity: true) {
                    let start = startOfName(above: last.name, in: above, width: nameWidth,
                                            needsQuantity: result.items.count == 1 && !isPastAddress)
                    closed.name = tidyName(joined(start + [last.name] + wordsAbove))
                    result.items[result.items.count - 1] = closed
                    openItems[openItems.count - 1] = nil
                    continue
                }
                // Numbers with no name of their own may belong to the line just added.
                // (Not when both have a barcode: two things that cost the same.)
                let isAnotherBarcode = startsWithBarcode(raw) && itemRows.last.map { startsWithBarcode(rows[$0]) } == true
                if nameAbove == nil, !hasLetters(row.label), !isAnotherBarcode, let last = result.items.last,
                   let merged = merge(line, into: last, printedQuantity: !row.numbers.isEmpty) {
                    result.items[result.items.count - 1] = merged
                    continue
                }
                if pricesAreForOne, line.quantity > 1, row.unitPrice == nil {
                    line.unitPrice = line.total
                    line.total = line.total * line.quantity
                }
                result.items.append(line)
                itemRows.append(index)
                openItems.append(hasOwnName ? wordsAbove : nil)
                if clean(raw).range(of: "^\\d{1,3}\\s*[xX×]\\s", options: .regularExpression) != nil
                    || ((quantityIsInFront || quantitiesComeFirst) && hasOwnName && nextWordDidNotFit(row.label, below: index)) {
                    continuing = result.items.count - 1
                }
            }
        }
        // Prices with two decimals are rounded to 0.01, dinars to 0.001.
        let hasDinars = hasDinars(rows)
        if totals.isEmpty { totals = paidTotals }
        // "Sub Total 17.700", "Total (Excl. VAT) 16.372", and the rest is hidden: the VAT is in the prices.
        if let beforeVat, let subtotal, result.vat == .zero, (subtotal - beforeVat).fils * 5 < subtotal.fils {
            result.vat = subtotal - beforeVat
            vatSaysIncluded = true
        }
        // No total: what was paid less the change, when that is an amount seen above.
        if totals.isEmpty, let changeGiven {
            let items = result.items.reduce(Money.zero) { $0 + $1.total }
            totals = payments.map { $0 - changeGiven }.filter { $0 > .zero && ($0 == subtotal || $0 == items) }.prefix(1)
                .map { Total(amount: $0, isFinal: false, row: rows.count) }
        }
        // "70.00", "Pound  100.00", "Change  30.00": the total is what was given less the change.
        if totals.isEmpty, let changeGiven, let given = printed.last(where: { given in
            given.amount > changeGiven && printed.contains { $0.row < given.row && $0.amount == given.amount - changeGiven }
        }), let total = printed.last(where: { $0.row < given.row && $0.amount == given.amount - changeGiven }) {
            totals = [Total(amount: total.amount, isFinal: false, row: total.row)]
            // Printed without a word, it was taken for an item.
            if let index = itemRows.firstIndex(of: total.row), result.items.count > 1, itemRows.count == result.items.count {
                result.items.removeSubrange(index...)
                itemRows.removeSubrange(index...)
            }
        }
        func settled(_ draft: ParsedReceipt, services: [Money], totals: [Total]) -> ParsedReceipt {
            func with(_ rounding: Money) -> ParsedReceipt {
                var draft = draft
                draft.service = services.reduce(.zero, +) + max(rounding, .zero)
                draft.discount = draft.discount - min(rounding, .zero)
                settle(&draft, tolerance: hasDinars ? tolerance : 20, totals: totals, subtotal: subtotal, vatSaysIncluded: vatSaysIncluded, discountRow: discountRow, nothingFollows: unknown.isEmpty)
                return draft
            }
            let asPrinted = with(rounding)
            guard !asPrinted.addsUp, rounding != .zero else { return asPrinted }
            let other = with(.zero - rounding)
            return other.addsUp ? other : asPrinted
        }
        /// What the receipt charges, when some lines aren't what they seem: a fee under a name this
        /// app doesn't know, or a crossed-out one ("Delivery  0.590" that was free). Only when
        /// that makes everything add up to the fils.
        func solved(_ draft: ParsedReceipt, unknown: [Amount], totals: [Total]) -> ParsedReceipt? {
            // An amount printed again where it was paid is a total, whatever it's called.
            let paid = unknown.filter { amount in
                unknown.contains { $0.row != amount.row && $0.amount == amount.amount } || payments.contains(amount.amount)
            }
            // The known totals first, then the paid ones: the last printed is what was charged,
            // the ones before it are subtotals.
            var choices = totals.isEmpty ? [] : [totals]
            for amount in paid.sorted(by: { $0.row > $1.row }) where !choices.contains(where: { $0.contains { $0.amount == amount.amount } }) {
                choices.append([Total(amount: amount.amount, isFinal: false, row: amount.row)])
            }
            // No total at all: the amount that was paid, when it is what everything adds up to.
            if totals.isEmpty {
                choices += payments.map { [Total(amount: $0, isFinal: false, row: rows.count)] }
                // Or its word was misread ("Amount Duo"): with the VAT added, nothing else is as much.
                if draft.vat > .zero, draft.items.count > 1, let last = unknown.last { choices.append([Total(amount: last.amount, isFinal: false, row: last.row)]) }
            }
            for totals in choices {
                let lastRow = totals.map(\.row).max() ?? 0
                let fees = unknown.filter { fee in fee.row < lastRow && !paid.contains { $0.row == fee.row } }.prefix(4).map(\.amount)
                for chosen in (0..<(1 << fees.count)).sorted(by: { $0.nonzeroBitCount < $1.nonzeroBitCount }) {
                    let extra = fees.indices.filter { chosen & (1 << $0) != 0 }.map { fees[$0] }
                    let receipt = settled(draft, services: services + extra, totals: totals)
                    if receipt.addsUp { return receipt }
                }
            }
            for index in services.indices {
                var others = services
                others.remove(at: index)
                let receipt = settled(draft, services: others, totals: totals)
                if receipt.addsUp { return receipt }
            }
            return nil
        }
        let usual = settled(result, services: services, totals: totals)
        if usual.addsUp {
            // It agrees with a total in the middle ("Basket total"), but another one follows.
            let row = totals.last { $0.amount == usual.total }?.row ?? 0
            let later = (totals + paidTotals).filter { $0.row > row && $0.amount != usual.total && $0.amount != subtotal }
            if later.isEmpty { return usual }
            if let receipt = solved(result, unknown: unknown, totals: later) { return receipt }
            // A higher one printed twice is what was charged: a line above was misread.
            let isRepeated = later.contains { total in
                total.amount > (usual.total ?? .zero) && later.contains { $0.row != total.row && $0.amount == total.amount }
            }
            return isRepeated ? settled(result, services: services, totals: later) : usual
        }
        if let receipt = solved(result, unknown: unknown, totals: totals) { return receipt }
        // One fee couldn't be read, and everything else could: it is what is missing.
        if unreadFees == 1, let total = totals.last?.amount, let subtotal, subtotal == result.items.reduce(.zero, { $0 + $1.total }) {
            let missing = total + result.discount - subtotal - services.reduce(.zero, +)
            if missing > .zero {
                let receipt = settled(result, services: services + [missing], totals: totals)
                if receipt.addsUp { return receipt }
            }
        }
        // The dot of the total was lost, or its label is on another row: it is what the items cost.
        if result.items.count > 0, result.items.count == itemRows.count {
            let items = result.items.reduce(Money.zero) { $0 + $1.total }
            for total in totalsWithoutDot where total.row > (itemRows.last ?? 0) {
                let receipt = settled(result, services: services, totals: [Total(amount: Money(fils: total.digits * (hasDinars ? 1 : 10)), isFinal: true, row: total.row)])
                if receipt.addsUp { return receipt }
            }
            let below = printed.filter { $0.row > (itemRows.last ?? 0) }.map(\.amount)
            // "78.07", "10.93", "89.00": before VAT, the VAT, and both, which is what the items cost.
            if services.isEmpty, let at = below.indices.dropFirst(2).first(where: { below[$0] == items && below[$0 - 2] + below[$0 - 1] == items && below[$0 - 1] < below[$0 - 2] }) {
                var receipt = result
                receipt.vat = below[at - 1]
                receipt.discount = .zero
                receipt.vatIncluded = true
                receipt.vatUncertain = false
                receipt.total = items
                receipt.addsUp = true
                return receipt
            }
            if services.isEmpty, result.discount == .zero, result.vat > .zero, below.filter({ $0 == items }).count > 1, !below.contains(where: { $0 > items }) {
                var receipt = result
                receipt.vat = .zero
                receipt = settled(receipt, services: [], totals: [Total(amount: items, isFinal: true, row: rows.count)])
                if receipt.addsUp { return receipt }
            }
        }
        // Paid exactly, twice the same amount, and the total says something else: it was misread.
        if hasNoChange, totals.count == 1, let paid = payments.last, paid != totals[0].amount,
           (payments + paidTotals.map(\.amount)).filter({ $0 == paid }).count > 1 {
            totals = [Total(amount: paid, isFinal: true, row: totals[0].row)]
            let receipt = settled(result, services: services, totals: totals)
            if receipt.addsUp || !usual.addsUp { return receipt }
        }
        /// The lines after a sum are fees. "1 GYOZA  15.000" can't be one.
        func fees(from index: Int) -> [Amount]? {
            // Rows without a name are a VAT table.
            let rest = result.items.indices[index...].filter { result.items[$0].name != noName }
            guard !rest.contains(where: { startsWithQuantity(clean(rows[itemRows[$0]])) }) else { return nil }
            return rest.map { Amount(amount: result.items[$0].total, row: itemRows[$0]) }
        }
        // A subtotal under a name this app doesn't know was taken for an item: it is as much as
        // all the lines above it. What follows it isn't an item either.
        // (From the bottom: "Karak 3.000" may by chance cost as much as the lines above it.)
        for index in result.items.indices.dropFirst().reversed()
        where result.items[..<index].reduce(.zero, { $0 + $1.total }) == result.items[index].total {
            var shorter = result
            shorter.items = Array(result.items[..<index])
            guard let rest = fees(from: index + 1) else { continue }
            if let receipt = solved(shorter, unknown: rest + unknown, totals: totals) { return receipt }
            // Nothing was added to it: it is the total itself. Only when it is printed again,
            // or an item that costs as much as the ones above it would be lost.
            let printed = (rest + unknown).map(\.amount) + payments
            if totals.isEmpty, !printed.isEmpty, printed.allSatisfy({ $0 == result.items[index].total }) {
                let total = Total(amount: result.items[index].total, isFinal: false, row: itemRows[index])
                let receipt = settled(shorter, services: services, totals: [total])
                if receipt.addsUp { return receipt }
            }
        }
        // "Food  15.545" and "Beverage  1.727" under the items: together as much as all of them.
        for start in result.items.indices.dropFirst() {
            let items = result.items[..<start].reduce(.zero) { $0 + $1.total }
            var sum = Money.zero
            for end in result.items.indices[start...] {
                sum = sum + result.items[end].total
                guard sum <= items else { break }
                guard sum == items, end > start else { continue }
                var shorter = result
                shorter.items = Array(result.items[..<start])
                if let rest = fees(from: end + 1), let receipt = solved(shorter, unknown: rest + unknown, totals: totals) { return receipt }
            }
        }
        // A price was misread, so the sums can't show it: then the words have to.
        let kinds = result.items.reversed().prefix { categoryWords.contains(plain($0.name)) }.count
        if kinds > 0, kinds < result.items.count {
            result.items.removeLast(kinds)
            return settled(result, services: services, totals: totals)
        }
        return usual
    }

    // MARK: Names on several rows

    /// About how many letters fit beside the prices: the longest name.
    private static func widestName(_ rows: [String]) -> Int {
        var widest = 20
        for (index, row) in rows.enumerated() {
            guard let label = split(row)?.label, !isSummary(label) else { continue }
            // Numbers only: the name is on the row above.
            let name = hasLetters(label) || index == 0 || split(rows[index - 1]) != nil ? label : clean(rows[index - 1])
            widest = max(widest, name.count)
        }
        return widest
    }

    /// "7 OREO BLIZZARD  4.200", "1 FROZEN YOGURT  0.800": nearly every item is printed like this.
    private static func startMostlyWithQuantity(_ rows: [String]) -> Bool {
        var with = 0, all = 0
        for row in rows {
            guard let label = split(row)?.label, hasLetters(label) else { continue }
            if isSummary(label) { if all > 0 { break } else { continue } }
            all += 1
            if startsWithQuantity(label) { with += 1 }
        }
        return with > 1 && with * 5 >= all * 3
    }

    /// "Line Amt.", also when a letter was misread.
    private static func isLineAmount(_ label: String) -> Bool {
        let words = plain(label)
        return lineAmountWords.contains(words) || words.range(of: "^[li1][il1]ne am\\w{1,2}$", options: .regularExpression) != nil
    }

    private static func startsWithBarcode(_ raw: String) -> Bool {
        raw.range(of: "^\\s*\\d{8,14}(?!\\S)", options: .regularExpression) != nil
    }

    /// "1.116kg @ 0.475": numbers, not a name.
    private static func isWeight(_ text: String) -> Bool {
        text.range(of: "(?i)^\\d{1,3}[.,]\\d{1,3}\\s?kg(?:$|[^\\p{L}]*\\d)", options: .regularExpression) != nil
    }

    /// "1 ROASTED TOMATO &", "2x Juice".
    private static func startsWithQuantity(_ text: String) -> Bool {
        text.range(of: "^\\d{1,2}\\s*[xX×*]?\\s+(?=.*\\p{L}{2})", options: .regularExpression) != nil
    }

    /// The row can't be the end of a name: "TOMATO &", "USB-", "Rice with", "(1 Year".
    private static func isUnfinished(_ text: String) -> Bool {
        text.range(of: "(?i)(?:[&+,/]|(?<=^|\\s)\\p{L}[^\\s-]*-|\\s(?:and|with|of|in|مع))$|\\([^)]*$", options: .regularExpression) != nil
    }

    /// The rows above `name` that are the start of it, from the top. A name goes on below only
    /// when it is unfinished, or when its next word didn't fit. With `needsQuantity`, the second
    /// reason counts only for "1 ROASTED TOMATO": other words may be a heading or an address.
    private static func startOfName(above name: String, in rows: some BidirectionalCollection<String>, width: Int, needsQuantity: Bool) -> [String] {
        var next = name
        var start: [String] = [], sure = 0
        for row in rows.reversed().prefix(4) {
            let word = next.prefix { $0 != " " }
            guard !row.contains(":"), !isLeftOut(row), !hasWord(quantityWords, in: plain(row)), isUnfinished(row) || (row.count + 1 + word.count) * 100 >= width * 85 else { break }
            start.insert(row, at: 0)
            if sure == start.count - 1, isUnfinished(row) { sure = start.count }
            if startsWithQuantity(row) { return start }
            next = row
        }
        return needsQuantity ? Array(start.suffix(sure)) : start
    }

    /// One name again: "USB-" and "A+Type-C" have no space between them.
    private static func joined(_ rows: [String]) -> String {
        rows.dropFirst().reduce(rows.first ?? "") { name, row in
            name.range(of: "\\p{L}-$", options: .regularExpression) != nil ? name + row : name + " " + row
        }
    }

    /// "No Tomatoes", "4x No Tomatoes": how the item is made, not its name.
    private static func isLeftOut(_ text: String) -> Bool {
        text.range(of: "(?i)^(?:\\d{1,2}\\s*[x×]\\s*)?(?:no|without)\\s\\p{L}", options: .regularExpression) != nil
    }

    /// The words under "1 x Angus": not another line, a modifier ("--") or a note ("**").
    private static func isRestOfName(_ text: String, raw: String) -> Bool {
        let outsideBrackets = text.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        return !raw.contains("--") && !isLeftOut(text)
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
        } else if line.quantity > 1, line.unitPrice == last.total { // "Ring 10.00" above "4  10  40"
            merged = .init(name: last.name, quantity: line.quantity, unitPrice: line.unitPrice, total: line.total)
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
    /// The most a bill is rounded by, in fils.
    static let roundedBy = 10
    /// More than this isn't rounding, whatever the row says.
    private static let mostRounding = 100
    private static func agrees(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= tolerance }

    /// Finds the printed total that agrees with the items, and with it whether VAT is
    /// already in the prices.
    private static func settle(_ result: inout ParsedReceipt, tolerance: Int, totals: [Total], subtotal: Money?,
                               vatSaysIncluded: Bool, discountRow: Int, nothingFollows: Bool) {
        let items = result.items.reduce(0) { $0 + $1.total.fils }
        let vat = result.vat.fils
        func expected(discount: Bool, vatIncluded: Bool) -> Int {
            items + result.service.fils - (discount ? result.discount.fils : 0) + (vatIncluded ? 0 : vat)
        }
        func agrees(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= tolerance }

        // The end of the photo is missing: the subtotal is all there is, and nothing was added to it.
        var totals = totals
        if totals.isEmpty, nothingFollows, vat == 0, result.service == .zero, result.discount == .zero, let subtotal {
            totals = [Total(amount: subtotal, isFinal: false, row: 0)]
        }
        // Or the last amount is called "Subtotal", with the VAT and service already in it.
        if totals.isEmpty, nothingFollows, items > 0, let subtotal, vat > 0 || result.service > .zero,
           agrees(subtotal.fils, expected(discount: true, vatIncluded: vatSaysIncluded)) {
            totals = [Total(amount: subtotal, isFinal: false, row: 0)]
        }
        // A "net / grand / amount due" total first, then the one printed last.
        let ordered = totals.sorted { ($0.isFinal ? 1 : 0, $0.row) > ($1.isFinal ? 1 : 0, $1.row) }
        let vatOptions = vat == 0 ? [false] : (vatSaysIncluded ? [true, false] : [false, true])

        if items > 0 {
            // The amount before VAT is printed too ("Total Exclusive-Taxed items  1.940"): the
            // total that is higher by just the VAT is what was charged.
            let before = expected(discount: true, vatIncluded: true)
            if vat > Self.roundedBy * 2, subtotal.map({ agrees($0.fils, before) }) == true || totals.contains(where: { agrees($0.amount.fils, before) }),
               let total = ordered.first(where: { abs($0.amount.fils - before - vat) <= Self.roundedBy }) {
                result.total = total.amount
                result.addsUp = true
                result.vatIncluded = false
                return
            }
            for total in ordered {
                for included in vatOptions where agrees(total.amount.fils, expected(discount: true, vatIncluded: included)) {
                    result.total = total.amount
                    result.addsUp = true
                    result.vatIncluded = included
                    return
                }
            }
            // Shops and delivery apps round what you pay: 9.558 becomes 9.550.
            for total in ordered where total.amount.fils % 5 == 0 {
                for included in vatOptions where abs(total.amount.fils - expected(discount: true, vatIncluded: included)) <= roundedBy {
                    result.total = total.amount
                    result.addsUp = true
                    result.vatIncluded = included
                    return
                }
            }
            // The item prices may already be the discounted ones. Only a total printed under
            // the discount (or a "net" one) can show that: one above it is the total before it.
            for total in ordered where result.discount > .zero && (total.row > discountRow || total.isFinal) {
                for included in vatOptions where agrees(total.amount.fils, expected(discount: false, vatIncluded: included)) {
                    result.total = total.amount
                    result.addsUp = true
                    result.vatIncluded = included
                    result.discount = .zero
                    return
                }
            }
        }

        // Nothing agrees (a line was misread) or no total was printed: best guess, and the
        // host is asked to check.
        result.total = ordered.first?.amount
        // "Total 1293.86", "VAT 181.14", "Total 1475.00": the one with the VAT in it.
        if vat > Self.roundedBy * 2, let withVat = totals.last(where: { total in
            (totals.map(\.amount) + [subtotal].compactMap { $0 }).contains { abs(total.amount.fils - $0.fils - vat) <= Self.roundedBy }
        }) { result.total = withVat.amount }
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
        /// "0.500 kg x 4.000": in thousandths. The price is then the one of a whole kilo.
        var weight: Int?
    }

    /// Two facts printed side by side ("عدد الأصناف 3   المطلوب 14.400") become two rows.
    private static func separatingPairs(_ row: String) -> [String] {
        let pieces = row.components(separatedBy: "  ")
        guard pieces.count > 2 else { return [row] }
        for at in pieces.indices.dropFirst() where at < pieces.count - 1 || clean(pieces[at]).last?.isNumber == true {
            guard clean(pieces[at - 1]).last?.isNumber == true, hasLetters(clean(pieces[at])), isSummary(pieces[at]),
                  hasLetters(clean(pieces[..<at].joined(separator: " "))) else { continue }
            return [pieces[..<at].joined(separator: "  ")] + separatingPairs(pieces[at...].joined(separator: "  "))
        }
        return [row]
    }

    /// "Karak  2.0  1.000": this receipt prints quantities with one decimal. A dot or a zero the
    /// camera missed ("20", "2.O") is put back, so 2.0 isn't taken for 20.
    private static func writingQuantities(_ rows: [String]) -> [String] {
        let end = "(?=\\s+-?\\d+[.,]\\d{3}\\s*$)"
        let rows = rows.map { $0.replacingOccurrences(of: "(?<=\\s)[Il|1]\\s?[.,]\\s?[0Oo]\(end)", with: "1.0", options: .regularExpression)
            .replacingOccurrences(of: "(?<=\\s)(\\d{1,2})\\s?[.,]\\s?[0Oo]\(end)", with: "$1.0", options: .regularExpression) }
        guard rows.contains(where: { $0.range(of: "\\s\\d{1,2}\\.0\(end)", options: .regularExpression) != nil }) else { return rows }
        return rows.map { $0.replacingOccurrences(of: "(?<=\\s\\s)([1-9]\\d?)\\s?0\(end)", with: "$1.0", options: .regularExpression) }
    }

    /// Whole amounts written the usual way: "Latte 2 24 48" → "Latte 2 24.00 48.00". Only in
    /// the table, or next to a word like "Total".
    private static func writingDecimals(_ raw: String, isInTable: Bool) -> String {
        var tokens = clean(raw).split(separator: " ").map(String.init)
        let words = plain(tokens.joined(separator: " "))
        let isAmountRow = isSummary(raw)
        if isAmountRow, hasWord(countWords, in: words), !hasWord(finalTotalWords, in: words) { return raw }
        guard isInTable || isAmountRow else { return raw }
        func value(_ token: String) -> Double? {
            token.range(of: "^\\d{1,5}(?:[.,]\\d{1,5})?$", options: .regularExpression) == nil ? nil
                : Double(token.replacingOccurrences(of: ",", with: "."))
        }
        var start = tokens.count
        while start > 0, value(tokens[start - 1]) != nil { start -= 1 }
        let count = tokens.count - start
        // A number alone is a size or a page, not an amount.
        guard count > 0, start > 0 || count > 1 else { return raw }
        // "Latte 1 45": in a table the last column is the amount.
        guard isAmountRow || count > 1 || (tokens.count > 2 && !raw.contains(":") && startsWithQuantity(tokens.joined(separator: " "))) || tokens[start].contains(where: { ".,".contains($0) }) else { return raw }
        // `item` works out which of the numbers before it is the quantity.
        if tokens[tokens.count - 1].allSatisfy(\.isNumber) { tokens[tokens.count - 1] += ".00" }
        // "25.9" and "42.9099" are amounts too.
        for index in start..<tokens.count {
            let parts = tokens[index].split(whereSeparator: { ".,".contains($0) })
            if parts.count == 2, parts[1].count == 1 { tokens[index] += "0" }
            if parts.count == 2, parts[1].count > 3, let exact = value(tokens[index]) {
                let cents = Int((exact * 100).rounded())
                tokens[index] = "\(cents / 100)." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
            }
        }
        return tokens.joined(separator: " ")
    }

    private static let pricePattern = "-?(?:\\d{1,3}(?:,\\d{3})+\\.\\d{2,3}|\\d{1,6}[.,]\\d{2,3})"

    /// Is there a price anywhere in this text? (Dates like 12.05.26 don't count.)
    static func hasPrice(_ text: String) -> Bool {
        clean(text).split(separator: " ").contains { price(String($0)) != nil }
    }

    /// "44.00  2 pcs @ 22.00" → "2 pcs @ 22.00 44.00", and the same by weight: "54.40  0.272 @ 200.00".
    private static func inOrder(_ text: String) -> String {
        guard text.contains("@"), let found = text.range(of: "(?<![\\d.,])\\d+[.,]\\d{2,3}\\s\\d{1,3}(?:[.,]\\d{3})?\\s?\\p{L}{0,3}\\s?@\\s?\\d+[.,]\\d{2,3}$", options: .regularExpression) else { return text }
        let parts = text[found].split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, let amount = price(parts[0]), let one = parts[1].split(whereSeparator: { " @".contains($0) }).last.flatMap({ price(String($0)) }),
              let count = Money(text: String(parts[1].prefix { $0.isNumber || ".,".contains($0) })),
              abs(one.fils * count.fils / 1000 - amount.fils) <= 10 else { return text }
        return text[..<found.lowerBound] + parts[1] + " " + parts[0]
    }

    /// "2 x Juice  1.000" → label "2 x Juice", BHD 1.000. nil when there is no price at the
    /// end. In rows with Arabic the price may also be at the start or between two names.
    static func split(_ raw: String) -> Row? {
        let text = inOrder(clean(raw))
        var tokens = text.split(separator: " ").map(String.init)
        guard let last = tokens.last else { return nil }
        // "1.116kg @ 0.475/kg  0.530" (the @ is often misread): the name is on the row above.
        if let amount = price(last), text.range(of: "(?i)^\\d{1,3}[.,]\\d{1,3}\\s?kg\\D{0,3}\\d?\\D{0,2}\\s\\d{1,3}[.,]\\d{2,3}\\s?(?:/?\\s?kg)?\\s\\S+$", options: .regularExpression) != nil {
            return Row(label: "", price: amount)
        }
        if price(last) == nil, !ReceiptRows.hasArabic(raw), let at = tokens.lastIndex(where: { price($0) != nil }),
           tokens.count - at <= 3, isSummary(tokens[..<at].joined(separator: " ")) {
            tokens.append(tokens.remove(at: at)) // "Delivery 20.00 via"
        } else if price(last) == nil {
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
        var decimals: [String] = []   // the same prices, as printed
        var hasSign = false
        /// Dinars have three decimals, so next to such a price "2.00" or "2.0" is a quantity.
        let hasDinarPrice = tokens.last.map { $0.range(of: "[.,]\\d{3}$", options: .regularExpression) != nil } == true
            && tokens.contains { price($0) != nil && $0.range(of: "[.,]\\d{3}$", options: .regularExpression) != nil }
        while let token = tokens.last {
            if hasDinarPrice, token.range(of: "^[1-9]\\d{0,2}\\.00?$", options: .regularExpression) != nil,
               let value = Int(token.prefix(while: \.isNumber)) {
                numbers.append((value, token))
                if token.hasSuffix(".0") { hasSign = true } // nothing else is printed like this
            } else if let value = price(token) {
                prices.append(value)
                decimals.append(token)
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
        var row = Row(label: tokens.joined(separator: " "), price: amount,
                      unitPrice: prices.count > 1 ? prices.last : nil,
                      numbers: numbers.map(\.value).reversed(), hasQuantitySign: hasSign)
        // "1 PCS x 1.727" and "0.500 kg x 4.000": how many, not a name.
        if tokens.count <= 2, let first = row.label.first, first.isNumber,
           let at = row.label.firstIndex(where: \.isLetter), unitWords.contains(plain(String(row.label[at...]))) {
            let count = row.label[..<at].trimmingCharacters(in: .whitespaces)
            if let value = quantity(count) ?? Int(count.replacingOccurrences(of: "[.,]0+$", with: "", options: .regularExpression)) {
                row.label = ""
                row.numbers.insert(value, at: 0)
            } else if hasSign, prices.count == 1, let weight = Money(text: count) {
                row.label = ""
                row.weight = weight.fils
            }
        }
        // "2.000 5.00 10.00" and "0.535 58.00 31.03": one of the two is how many (or the
        // weight), whichever way round the columns are.
        if prices.count == 3 {
            let (b, a) = (prices[1].fils, prices[2].fils)
            if abs(a * b / 1000 - amount.fils) <= max(10, amount.fils / 200) {
                // The quantity has its own number of decimals; if not, it's the whole one.
                func places(_ text: String) -> Int { text.reversed().prefix(while: \.isNumber).count }
                let firstIsQuantity = places(decimals[2]) != places(decimals[0])
                    || (places(decimals[1]) == places(decimals[0]) && a % 1000 == 0 && (b % 1000 != 0 || a <= b))
                let (count, unit) = firstIsQuantity ? (a, prices[1]) : (b, prices[2])
                if count % 1000 == 0 {
                    row.unitPrice = unit
                    row.numbers.append(count / 1000)
                } else {
                    row.unitPrice = nil // sold by weight: one piece with its own price
                }
            }
        }
        return row
    }

    /// A bigger number without an "x" is a size, like the 330 of "Pepsi 330".
    private static let mostWithoutSign = 99

    /// Works out the quantity and unit price of an item row.
    private static func item(_ row: Row, hasQuantityColumn: Bool, priceComesFirst: Bool,
                             quantityIsInFront: Bool, nameAbove: String?) -> ParsedReceipt.Line {
        var row = row
        var numbers = row.numbers
        // "1 Lollipop  3  3.00" under "Qty  Item  Price  Total": the 3 is the price of one.
        if quantityIsInFront, row.unitPrice == nil, numbers.count == 1, let front = Int(row.label.prefix(while: \.isNumber)),
           front * numbers[0] * 1000 == row.price.fils {
            row.unitPrice = Money(fils: numbers.removeLast() * 1000)
        }
        // "9  1  9.00", "10  37  370": the price of one was printed without decimals.
        if row.unitPrice == nil, numbers.count > 1 {
            let (a, b) = (numbers[numbers.count - 2], numbers[numbers.count - 1])
            if a * b * 1000 == row.price.fils {
                row.unitPrice = Money(fils: (priceComesFirst ? a : b) * 1000)
                numbers.removeLast(2)
                numbers.append(priceComesFirst ? b : a)
            }
        }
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
            } else if row.label.isEmpty, numbers.count == 2, quantityIsInFront || (numbers[0] == 1 && numbers[1] >= 28) {
                quantity = numbers[0] // "1  42  1250.00  500.00": 42 is the size
                numbers = []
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
        // "2 @ 1.850 Bread": the number and its price stand in front of the name.
        if let front = name.range(of: "^\\d{1,3}\\s*[xX×*@]\\s*\\d+[.,]\\d{2,3}\\s+(?=\\D)", options: .regularExpression) {
            quantity = quantity ?? Int(name[front].prefix(while: \.isNumber))
            name = String(name[front.upperBound...])
        }
        // "2.000 Water": the quantity column comes first and has decimals.
        if let front = name.range(of: "^\\d{1,3}[.,]\\d{1,3}\\s+(?=\\D)", options: .regularExpression) {
            if name[front].range(of: "[.,]0+\\s", options: .regularExpression) != nil {
                quantity = quantity ?? Int(name[front].prefix(while: \.isNumber))
            }
            name = String(name[front.upperBound...])
        }
        name = withoutUnits(name)
        if !hasLetters(name), let above = nameAbove { name = above }

        // A number in front: "2 x Juice", "2 Juice". With the quantity already known from
        // its own column, it is only the line number.
        if plain(name).hasPrefix("7 up") {
            // A drink, not seven of them.
        } else if quantity != nil, name.range(of: "^\\d{1,3}[xX×*]\\d", options: .regularExpression) != nil {
            // "2X40W lamp" with its own quantity: a size.
        } else if let front = name.range(of: "^\\d{1,3}\\s*[xX×*]\\s*(?=\\S)|^\\d{1,2}\\s+(?=\\D|7 ?(?:UP|Up|up)\\b)", options: .regularExpression) {
            // Read before `name` changes: `front` is a place in the old text only.
            let number = Int(name[front].filter(\.isNumber))
            let hasTimesSign = name[front].contains(where: { "xX×*".contains($0) })
            name = String(name[front.upperBound...])
            // With a quantity column, a bare number in front is only the line's number.
            if !hasQuantityColumn || hasTimesSign {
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

    /// "Tomato جرام" → "Tomato"; "# each" → "".
    private static func withoutUnits(_ name: String) -> String {
        var words = name.split(separator: " ").map(String.init)
        if words.count > 1, ["SR", "ZR", "ZRL"].contains(words.last) { words.removeLast() } // a tax group
        // "Cream 1 LTR pc" is one litre: the size stays.
        func isSize(_ word: String) -> Bool {
            words.count > 2 && ["ltr", "kg", "g", "gm"].contains(plain(word)) && Int(words[words.count - 2]) != nil
        }
        while let last = words.last, (unitWords.contains(plain(last)) && !isSize(last)) || last.allSatisfy({ $0 == "#" }) { words.removeLast() }
        return words.contains(where: hasLetters) ? words.joined(separator: " ") : ""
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

    private static let currency = "(?:EGP|E0P|EGF|E[£€]|L\\.?E\\.?|RM|MYR|INR|PKR|SAR|SR|AED|KWD|KD|QAR|OMR|USD|EUR|[$€£]|ج\\s?\\.\\s?م\\.?|(?<=\\s)ج(?=\\s|$)|جنيه|ريال|درهم|دينار)"

    /// Latin digits, no currency, one space between words, and one way to write a minus.
    static func clean(_ raw: String) -> String {
        if let known = cleaned.object(forKey: raw as NSString) { return known as String }
        let text = cleanedUp(raw)
        cleaned.setObject(text as NSString, forKey: raw as NSString)
        return text
    }

    /// The same rows are read in several ways, and the patterns are slow: each is cleaned once.
    /// 📘 Learning note: `NSCache` is like a dictionary that several threads may use at the
    /// same time, and that empties itself when the phone is short of memory.
    private static let cleaned = NSCache<NSString, NSString>()

    private static func cleanedUp(_ raw: String) -> String {
        var text = ""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669: text += String(scalar.value - 0x0660)  // ٠١٢…
            case 0x06F0...0x06F9: text += String(scalar.value - 0x06F0)
            case 0x066B: text += "."                                     // ٫ decimal mark
            case 0x066C: text += ","                                     // ٬ thousands
            case 0x066A: text += "%"
            case 0xFF08: text += "("
            case 0xFF09: text += ")"
            case 0x2212, 0x2013, 0x2014: text += "-"
            case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069, 0x0640: break // direction marks, ـ
            default: text.unicodeScalars.append(scalar)
            }
        }
        let steps: [(String, String)] = [
            ("(?i)(?<=BHD|BD)\\s?O(?=[.,\\s]?\\d)", "0"),                     // "BHDO.160"
            ("(?<![\\p{L}\\d])[OoQ](?=[.,]\\d{2,3}(?!\\d))", "0"),             // "O.925"
            ("(?<![\\d:.,])(\\d{1,4}):(\\d{3})(?![\\d:])", "$1.$2"),            // "16:372"
            ("(?<![\\d.,])(\\d{1,3})(?:\\s?[.,]\\s|\\s[.,])(\\d{3})(?=\\s*(?:[A-Z]|BHD|BD)?\\s*$)", "$1.$2"), // "3. 255"
            ("(?<![\\d.,])(\\d{1,4})\\s([.,]\\d{2,3})$", "$1$2"),              // "33 .26"
            ("(?<![\\d.,])(\\d{1,4}[.,])\\s(\\d{2})$", "$1$2"),                 // "405. 00"
            ("(?<![\\d.,])(\\d{1,3})\\.(\\d{3})\\.(\\d{2})(?!\\S)", "$1$2.$3"),  // "1.099.00"
            ("(\\d[.,]\\d{2,3})@", "$1 @ "),                                // "2.000@65.00"
            ("(\\d[.,]\\d{2,3})[(\\[{|uU]$", "$1"),                         // "2.90(": a finger on the last zero
            ("(?<!\\S)0 (?=\\d{3}(?!\\S))", "0."),                           // "0 800": a faint dot
            ("(?<![\\d.,])(\\d{1,5})\\s?(?:L\\.{0,2}E\\.?|EGP)$", "$1.00"),        // "130L.E"
            ("(?<![\\p{L}\\d])(?:LE|EGP)\\s?(\\d+[.,]\\d)(?=\\s)", "$10"),              // "LE35.0  1  LE35.00": no room for the last digit
            ("(?i)(?<!\\p{L})(?:BHD|BD|B\\.D\\.?|د\\s?\\.\\s?ب\\.?)(?!\\p{L})", " "),
            // Other currencies, only next to a number: "LE. 45.00", "27.95 EGP", "ج.م 92.00".
            ("(?<![\\p{L}\\d])\(currency)\\s*(?=-?\\d)", " "),
            ("(?<=\\d)\\s*\(currency)(?![\\p{L}\\d])", " "),
            ("(\\d[.,]\\d{2,3})\\s+(?:\\d{1,2}(?:[.,]\\d+)?\\s?%|[#*]+)\\s*$", "$1"), // "15.71 5%", "59.90 #"
            ("^\\d{1,2}/\\d{1,2}\\s+\\d{1,2}:\\d{2}\\s?(?:[AaPp][Mm]?)?\\s?(?=[A-Z]{3})", ""),  // "06/02 2:44pTOTAL"
            ("(?<!\\S)\\*(?=-?\\d+[.,]\\d{2,3}(?!\\S))", ""),                 // "*99,00"
            ("(?i)^(total\\s*:?)\\s+(?:\\d{0,2}\\*|[^\\d\\s.,()-]{1,2})(?=\\d+[.,]\\d{2,3}$)", "$1 "), // "TOTAL T69.00"
            ("^(?!\\d)(.*[\\p{L}%\\d:])\\s+[xX](?=\\d+[.,]\\d{2,3}$)", "$1 "),       // "TOTAL x99.00", the same star misread
            ("\\s%\\d{1,2}(?=\\s+\\d+[.,]\\d{2,3}$)", ""),                    // "Bermuda %14 59,00"
            ("(\\d[.,]\\d{2,3})\\s+[Vv][\\doO]$", "$1"),                       // "81.50 V6": also a tax group
            ("(\\d[.,]\\d{2,3})\\s+(?:[A-Z]|SR0?|ZR|ZRL|TX|OS)$", "$1"),      // "6.15 T": the tax group
            ("(?<!\\S)\\.(?=\\d{2,3}(?!\\S))", "0."),                      // ".95"
            ("(\\d[.,]\\d{2}\\s+\\d+[.,]\\d)$", "$10"),                       // "12.95  25.9"
            ("^(\\d{1,2})(?=\\p{Lu}\\p{Ll}{2})", "$1 "),                        // "2Chicken"
            ("[._\\-]{2,}", " "),                                        // "Juice ...... 1.000"
            ("(?:\\s-\\s?)?(?<![\\d.,])\\d{8,14}(?![\\d.,])", " "),           // barcodes, "Cardigan - 8681387965124"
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

    /// Lists of words in the same spelling as the text they are looked for in.
    private static func words(_ list: String...) -> [String] { list.map(plain) }

    /// For comparing words: lowercase, no punctuation, and one spelling for Arabic letters
    /// that are written in different ways (أ/ا, ى/ي, ة/ه).
    private static func plain(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
            .replacingOccurrences(of: "ى", with: "ي")
            .replacingOccurrences(of: "ة", with: "ه")
            .replacingOccurrences(of: "[\\u064B-\\u0652]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^\\p{L}\\p{N}%]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// "Suntotal", "Totai", "Dalivery": one letter of a word that matters was misread.
    private static func respelled(_ text: String) -> String {
        text.split(separator: " ", omittingEmptySubsequences: false).map { word in
            keyWords.first { key in key.count == word.count && key != word && zip(key, word).filter { $0 != $1 }.count == 1 } ?? String(word)
        }.joined(separator: " ")
    }
    private static let keyWords = ["total", "subtotal", "delivery", "discount", "amount", "without"]

    /// True when one of the words is in the text as a whole word, so "Cardamom tea" is
    /// not taken for "card", nor "Ramadan box" for "mada".
    private static func hasWord(_ words: [String], in text: String) -> Bool {
        words.contains { word in
            // No pattern here: this runs for every word on every row, and patterns are slow.
            var from = text.startIndex
            while let found = text.range(of: word, range: from..<text.endIndex) {
                let isStart = found.lowerBound == text.startIndex || !text[text.index(before: found.lowerBound)].isLetter
                let isEnd = found.upperBound == text.endIndex || !text[found.upperBound].isLetter
                if isStart, isEnd { return true }
                from = found.upperBound
            }
            return false
        }
    }

    /// Where the first of these words is in the text.
    private static func position(of words: [String], in text: some StringProtocol) -> String.Index? {
        words.compactMap { hasWord([$0], in: String(text)) ? text.range(of: $0)?.lowerBound : nil }.min()
    }

    /// The first group of words comes before the second, and that one before the third.
    private static func isInOrder(_ groups: [[String]], in text: String) -> Bool {
        var rest = text[...]
        for group in groups {
            guard let at = position(of: group, in: rest) else { return false }
            rest = rest[at...]
            rest = rest.drop { $0 != " " }
        }
        return true
    }

    private static func hasLetters(_ text: String) -> Bool {
        text.range(of: "\\p{L}{2,}", options: .regularExpression) != nil
    }

    /// A product code such as "TABP779", not a name.
    private static func isCode(_ name: String) -> Bool {
        name.range(of: "^(?=.*\\d)[A-Z0-9/\\-]{5,}$", options: .regularExpression) != nil
    }

    private static let noName = "Item"

    private static func tidyName(_ text: String) -> String {
        let name = text.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".,:;-_*#|/^<>")))
        return name.isEmpty ? noName : name
    }
}
