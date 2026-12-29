// ReceiptRows.swift
// Puts the pieces of text found on a receipt photo back into rows, for ReceiptParser.
//
// 📘 Learning note: why rows have to be rebuilt
// Vision finds blocks of text and where they are on the photo. On a receipt the item name
// and its price are often far apart, so Vision returns them as two blocks. Blocks whose
// middle is at about the same height belong to one row.
//
// Reading direction: English receipts print the name on the left and the price on the
// right; Arabic ones are the other way round, and bilingual ones mix both. So the order is
// chosen for each row: the result always reads name first, price last.

import Foundation

enum ReceiptRows {
    /// One piece of text and where it is (Vision's box: 0…1, origin at the bottom left).
    struct Block {
        let text: String
        let box: CGRect
        /// How much the text goes up from left to right (0 when the photo is straight).
        var slope: Double = 0
    }

    /// Blocks at the same height become one row; rows go top to bottom.
    static func group(_ found: [Block]) -> [String] {
        let blocks = joiningSplitPrices(straightened(found))
        let sorted = blocks.sorted { $0.box.midY > $1.box.midY }
        var rows: [[Block]] = []
        for block in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - block.box.midY) < max(last.box.height, block.box.height) * 0.6 {
                rows[rows.count - 1].append(block)
            } else {
                rows.append([block])
            }
        }
        // An Arabic receipt may still have an English name on a row: "0.300 … Pepsi".
        let isArabicReceipt = blocks.contains { hasArabic($0.text) }
        let lines = rows.map { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text) }
        let isRightToLeft = lines.contains(where: isRightToLeftHeader)
        return lines.map {
            readingOrder($0, isArabicReceipt: isArabicReceipt, isRightToLeft: isRightToLeft).joined(separator: "  ")
        }
    }

    /// The table's header has the names on the right: "القيمة  السعر  الكمية  الصنف".
    private static func isRightToLeftHeader(_ line: [String]) -> Bool {
        guard line.count > 2, !line.contains(where: ReceiptParser.hasPrice),
              let name = line.lastIndex(where: ReceiptParser.isNameHeader),
              let amount = line.firstIndex(where: ReceiptParser.isAmountHeader) else { return false }
        return name > amount
    }

    /// On a tilted photo the price at the end of a row is as high as the name of another
    /// one, so the rows are levelled first.
    static func straightened(_ blocks: [Block]) -> [Block] {
        // Long pieces show the tilt best; the middle one ignores a few wrong ones.
        let slopes = blocks.filter { $0.box.width > $0.box.height * 3 }.map(\.slope).sorted()
        guard !slopes.isEmpty else { return blocks }
        let slope = slopes[slopes.count / 2]
        guard slope != 0 else { return blocks }
        return blocks.map { block in
            Block(text: block.text, box: block.box.offsetBy(dx: 0, dy: -slope * block.box.midX), slope: 0)
        }
    }

    /// Narrow receipts (delivery apps) wrap a price onto two lines: "BHD3." and "900"
    /// under it. The two become one piece, where the first one is.
    static func joiningSplitPrices(_ blocks: [Block]) -> [Block] {
        var result = blocks.sorted { $0.box.midY > $1.box.midY }
        var index = 0
        while index < result.count {
            let top = result[index]
            let startsPrice = top.text.range(of: "(?:(?:BHD|BD)\\s*[\\dO]{1,4}\\s?[.,]?|\\d[.,])$", options: .regularExpression) != nil
            let rest = !startsPrice ? nil : result.indices.dropFirst(index + 1).first { other in
                let box = result[other].box
                return result[other].text.range(of: "^[.,]?\\s?\\d{3}$", options: .regularExpression) != nil
                    && top.box.midY - box.midY < top.box.height * 2.2
                    && box.minX < top.box.maxX && box.maxX > top.box.maxX - box.width * 2
                    && box.maxX < top.box.maxX + box.width
            }
            if let rest {
                var text = top.text.trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
                text = text.replacingOccurrences(of: "(BHD|BD)\\s*O", with: "$10", options: .regularExpression)
                text += "." + result[rest].text.filter(\.isNumber)
                result[index] = Block(text: text, box: top.box)
                result.remove(at: rest)
            }
            index += 1
        }
        return result
    }

    /// `texts` come left to right. On an Arabic receipt, a price on the left and words on the right is a
    /// right-to-left row, so it is turned round. Otherwise only neighbouring Arabic pieces
    /// swap, because Arabic words are read from the right.
    static func readingOrder(_ texts: [String], isArabicReceipt: Bool, isRightToLeft: Bool = false) -> [String] {
        guard let first = texts.first, let last = texts.last, texts.count > 1 else { return texts }
        if isArabicReceipt, ReceiptParser.hasPrice(first), !ReceiptParser.hasPrice(last) { return texts.reversed() }
        // Whole amounts ("50  الإجمالى") are turned round only when the row makes it clear.
        if isNumber(first), isRightToLeft || (isArabicReceipt && hasArabic(last) && (isNumber(texts[1]) || ReceiptParser.isSummary(last))),
           !(ReceiptParser.hasPrice(last) && texts.contains { !isNumber($0) && !ReceiptParser.hasPrice($0) }) { return texts.reversed() }
        var result: [String] = []
        var arabic: [String] = []
        for text in texts {
            if hasArabic(text), !hasLatin(text) {
                arabic.append(text)
            } else {
                result += arabic.reversed()
                arabic = []
                result.append(text)
            }
        }
        return result + arabic.reversed()
    }

    /// Only a number, whole or with decimals: "4", "٤٠", "35.000".
    private static func isNumber(_ text: String) -> Bool {
        ReceiptParser.clean(text).range(of: "^-?[\\d.,]*\\d$", options: .regularExpression) != nil
    }

    /// Arabic letters (not only Arabic digits).
    static func hasArabic(_ text: String) -> Bool {
        text.range(of: "[\\p{Arabic}&&\\p{L}]", options: .regularExpression) != nil
    }

    private static func hasLatin(_ text: String) -> Bool {
        text.range(of: "[A-Za-z]", options: .regularExpression) != nil
    }
}
