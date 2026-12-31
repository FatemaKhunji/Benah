// ReferenceFinder.swift
// Finds the reference number in the text of a payment screenshot (BenefitPay or a bank app).
//
// The text comes from Apple's Vision, on the phone (ReceiptScanner.privateRows): nothing is
// uploaded and nothing is logged. A wrong reference is worse than none, so only a value next
// to its own label counts, and anything unclear gives nil.

import Foundation

enum ReferenceFinder {
    /// `rows`: the screenshot's lines, top to bottom. A bank often shows several references:
    /// the best kind wins (see `Kind`), and the first on the page among the same kind.
    /// `withoutLabel`: also accepts a bank's FT number whose label wasn't read. Not for a first
    /// reading: a label it couldn't read may say the number is somebody else's.
    nonisolated static func reference(in rows: [String], withoutLabel: Bool = true) -> String? {
        let rows = rows.map(clean).filter { !$0.isEmpty }
        let found = rows.indices.compactMap { index -> (kind: Kind, value: String)? in
            guard let label = label(rows[index]) else { return nil }
            let beside = words(label.rest)
            let under = index + 1 < rows.count ? words(rows[index + 1]) : []
            // A BenefitPay number may be cut in two, or go on in the next line.
            let value = benefitPay(beside, under) ?? benefitPay(under, []) ?? onlyReference(beside.isEmpty ? under : beside)
            // An FT number has no small letters: "XYz89" is a misread "XYZ89".
            return value.map { (label.kind, isShape(transferShape, $0) ? $0.uppercased() : $0) }
        }
        return Kind.allCases.lazy.compactMap { kind in found.first { $0.kind == kind }?.value }.first
            ?? only(benefitPayShape, in: rows)
            ?? (withoutLabel ? only(transferShape, in: rows)?.uppercased() : nil)
    }

    // MARK: - File name

    /// ila prints no reference on its PDF: it is only at the end of the file name,
    /// "transaction-<the sender's IBAN>-<4 letters, yymmdd, 6 digits>.pdf". Only that whole
    /// shape counts (a copy may end in " 2", "(1)", "-1" or "_1"), and never the IBAN.
    nonisolated static func reference(inFileName name: String) -> String? {
        let shape = #"^transaction-BH[0-9]{2}[A-Z]{4}[A-Z0-9]{14}-([A-Z]{4}([0-9]{6})[0-9]{6})(?: ?\([0-9]{1,2}\)|[ _-][0-9]{1,2})?\.pdf$"#
        guard let regex = try? NSRegularExpression(pattern: shape, options: .caseInsensitive),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let value = Range(match.range(at: 1), in: name), let day = Range(match.range(at: 2), in: name),
              isDate(name[day]) else { return nil }
        return name[value].uppercased()
    }

    /// yymmdd, a day that exists.
    private nonisolated static func isDate(_ text: Substring) -> Bool {
        let digits = text.compactMap(\.wholeNumberValue)
        guard digits.count == 6 else { return false }
        return DateComponents(calendar: Calendar(identifier: .gregorian), year: 2000 + digits[0] * 10 + digits[1],
                              month: digits[2] * 10 + digits[3], day: digits[4] * 10 + digits[5]).isValidDate
    }

    // MARK: - BenefitPay

    /// BenefitPay's numbers have their own shape: digits, "-BP", digits, letters.
    private nonisolated static let benefitPayShape = "[0-9]{8,12}-BP[0-9]{8,12}[A-Z]{2,6}"

    /// A BenefitPay number written in `words`, also in pieces or ending in the next line.
    private nonisolated static func benefitPay(_ words: [String], _ next: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        func whole(_ words: [String]) -> String? {
            // The dash may be lost where the number was cut.
            let text = words.joined().replacingOccurrences(of: "^([0-9]+)-?BP", with: "$1-BP", options: .regularExpression)
            return text.range(of: "^\(benefitPayShape)$", options: .regularExpression) != nil ? text : nil
        }
        return whole(words) ?? (next.count == 1 ? whole(words + next) : nil)
    }

    /// The banks' transfer numbers: "FT", the year, the day of the year (001–366), five letters or digits.
    private nonisolated static let transferShape = "(?i:FT[0-9]{2}(?:00[1-9]|0[1-9][0-9]|[12][0-9]{2}|3[0-5][0-9]|36[0-6])[A-Z0-9]{5})"

    private nonisolated static func isShape(_ shape: String, _ text: String) -> Bool {
        text.range(of: "^\(shape)$", options: .regularExpression) != nil
    }

    /// For a label that was misread: the only number of that shape on the page. Two different
    /// ones, or one in a line the sender typed, don't count.
    private nonisolated static func only(_ shape: String, in rows: [String]) -> String? {
        let found = Set(rows.indices.compactMap { index -> String? in
            // The row above matters only when it's a label without its value.
            let above = index > 0 ? rows[index - 1] : ""
            guard !isNotOurs(rows[index]), above.contains(where: \.isNumber) || !isNotOurs(above),
                  let range = rows[index].range(of: "(?<![A-Za-z0-9-])\(shape)(?![A-Za-z0-9-])", options: .regularExpression)
            else { return nil }
            return String(rows[index][range])
        })
        return found.count == 1 ? found.first : nil
    }

    private nonisolated static func isNotOurs(_ row: String) -> Bool {
        words(row).contains { isLike($0.lowercased(), anyOf: notOurs) }
    }

    // MARK: - Labels

    /// Best first.
    private enum Kind: CaseIterable {
        /// "FT Reference", "Transfer Reference", "Reference No."
        case bank
        /// "EFTS Reference", Fawri, Fawateer
        case network
        /// "Transaction ID"
        case transaction
        /// The card network's "RRN"
        case card
    }

    /// The label a row starts with (Arabic: or ends with), and what the row says beside it.
    /// Labels may be read with a small mistake ("Referonce"); values never may.
    private nonisolated static func label(_ row: String) -> (kind: Kind, rest: String)? {
        var text = row
        for (pattern, new) in [("[:#]", " "), (#"(?i)\b(ref|no)\."#, "$1 "), ("(?<=[A-Za-z])/(?=[A-Za-z])", " "),
                               (#"(?i)\b(reference|ref)(no|number|id)\b"#, "$1 $2")] {
            text = text.replacingOccurrences(of: pattern, with: new, options: .regularExpression)
        }
        let all = words(text), arabic = all.filter(isArabic), others = all.filter { !isArabic($0) }
        // Text the sender typed, or somebody else's number.
        guard !isNotOurs(text) else { return nil }
        let arabicKind = arabicKind(arabic)
        // Arabic beside an English label must be the same label in Arabic.
        if !arabic.isEmpty, arabicKind == nil { return nil }
        if let english = englishLabel(others) {
            return (min(english.kind, arabicKind), english.rest.joined(separator: " "))
        }
        return arabicKind.map { ($0, others.joined(separator: " ")) }
    }

    private nonisolated static let notOurs = [
        "customer", "beneficiary", "sender", "remitter", "payee", "payer", "purpose", "remarks", "remark", "notes", "note",
        "description", "narration", "message", "comment", "account", "iban", "mobile",
        "المستفيد", "العميل", "الزبون", "المرسل", "الغرض", "غرض", "ملاحظات", "ملاحظه", "الوصف", "البيان", "الحساب", "الهاتف", "الايبان",
    ]

    private nonisolated static func min(_ kind: Kind, _ other: Kind?) -> Kind {
        Kind.allCases.first { $0 == kind || $0 == other } ?? kind
    }

    private nonisolated static func englishLabel(_ words: [String]) -> (kind: Kind, rest: [String])? {
        let lower = words.map { $0.lowercased() }
        func isNumberWord(_ index: Int) -> Bool {
            lower.indices.contains(index) && isLike(lower[index], anyOf: ["number", "num", "no", "nr", "id", "code"])
        }
        // At most three words before it, without digits: "Bank Transfer Reference".
        for index in lower.indices.prefix(4) {
            let before = lower[..<index]
            guard before.allSatisfy({ !$0.contains(where: \.isNumber) }) else { return nil }
            let rest = Array(words.dropFirst(index + (isNumberWord(index + 1) ? 2 : 1)))
            if lower[index] == "rrn" { return (.card, rest) }
            if lower[index] == "ref" || (isLike(lower[index], anyOf: ["reference"]) && !lower[index].hasPrefix("pref")) {
                if before.contains(where: { isLike($0, anyOf: ["retrieval"]) }) { return (.card, rest) }
                let isNetwork = before.contains { isLike($0.trimmingCharacters(in: ["+"]), anyOf: ["efts", "fawri", "fawateer"]) }
                return (isNetwork ? .network : .bank, rest)
            }
            if isNumberWord(index + 1), isLike(lower[index], anyOf: ["transaction", "transfer", "payment", "txn", "trans"]) {
                return (.transaction, rest)
            }
        }
        return nil
    }

    private nonisolated static func arabicKind(_ words: [String]) -> Kind? {
        guard (1...5).contains(words.count) else { return nil }
        if words.contains(where: { isLike($0, anyOf: ["مرجع", "المرجع", "مرجعي", "المرجعي"]) }) {
            return words.contains { isLike($0, anyOf: ["فوري", "فواتير"]) } ? .network : .bank
        }
        let isNumber = words.contains { ["رقم", "الرقم"].contains($0) }
        return isNumber && words.contains { isLike($0, anyOf: ["العمليه", "المعامله", "الحواله", "التحويل"]) } ? .transaction : nil
    }

    private nonisolated static func isArabic(_ word: String) -> Bool {
        word.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) }
    }

    /// The same word, or a long one with one letter read wrongly (two in a very long one).
    private nonisolated static func isLike(_ word: String, anyOf labels: [String]) -> Bool {
        labels.contains { label in
            if word == label { return true }
            let allowed = label.count >= 9 ? 2 : label.count >= 6 ? 1 : 0
            guard allowed > 0, abs(word.count - label.count) <= allowed else { return false }
            return distance(Array(word), Array(label)) <= allowed
        }
    }

    /// How many letters differ (Levenshtein).
    private nonisolated static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in a.indices {
            var diagonal = row[0]
            row[0] = i + 1
            for j in b.indices {
                let above = row[j + 1]
                row[j + 1] = Swift.min(above + 1, row[j] + 1, diagonal + (a[i] == b[j] ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }

    /// The words of a row, without punctuation around them or the app's Copy button.
    private nonisolated static func words(_ text: String) -> [String] {
        text.split(separator: " ")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ":;.,#-–—|()[]")) }
            .filter { !$0.isEmpty && !["copy", "نسخ"].contains($0.lowercased()) }
    }

    /// One word only: more could be a number read in pieces, or something else.
    private nonisolated static func onlyReference(_ words: [String]) -> String? {
        words.count == 1 && isReference(words[0]) ? words[0] : nil
    }

    // MARK: - Values

    private nonisolated static func isReference(_ text: String) -> Bool {
        func matches(_ pattern: String) -> Bool {
            text.range(of: "^(?:\(pattern))$", options: [.regularExpression, .caseInsensitive]) != nil
        }
        guard matches("[A-Z0-9-]{6,35}"), text.filter(\.isNumber).count >= 4 else { return false }
        let not = [
            #"BH[0-9X]{2}-?[A-Z]{4}[A-Z0-9-]{4,}"#,                     // IBAN, also with digits hidden
            #"(?:00)?973-?[0-9X]{8}|[1367][0-9]{7}|[1367][0-9]{3}-[0-9]{4}"#, // phone
            #"[0-9]{1,2}-(?:[0-9]{1,2}|[A-Z]{3,9})-(?:[0-9]{2}|[0-9]{4})"#,  // 28-12-2026, 28-Dec-2026
            #"[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}"#,                         // 2026-12-28
            #"20[0-9]{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01])"#,  // 20261228
            #"(?:0[1-9]|[12][0-9]|3[01])(?:0[1-9]|1[0-2])20[0-9]{2}"#,  // 28122026
            #"(?:BHD|BD)-?[0-9]+|[0-9]+(?:BHD|BD)"#,                    // amount
            #"[0-9]{4}(?:-[0-9X]{4}){2,3}"#,                            // card
        ]
        return !not.contains(where: matches) && !isCardNumber(text)
    }

    /// 13–19 digits that pass the check every card number passes (Luhn).
    private nonisolated static func isCardNumber(_ text: String) -> Bool {
        let digits = text.compactMap(\.wholeNumberValue)
        guard digits.count == text.count, (13...19).contains(digits.count), "3456".contains(text.prefix(1)) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let doubled = item.offset % 2 == 1 ? item.element * 2 : item.element
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }

    // MARK: - Text

    /// Letters of other alphabets that look exactly like Latin ones. Vision sometimes returns
    /// them for plain capitals: "AKPO" came back in Cyrillic, and the number was refused.
    private nonisolated static let lookAlikes: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(
        "АВЕЅІЈКМНОРСТУХԚԜавеѕіјкмнорстухԛԝ" + "ΑΒΕΖΗΙΚΜΝΟΡΤΥΧο",
        "ABESIJKMHOPCTYXQWaBesijkMHopcTyxqw" + "ABEZHIKMNOPTYXo"))

    /// Arabic digits become 0–9, long dashes "-", look-alike letters Latin; invisible direction marks, vowel marks and extra spaces go.
    private nonisolated static func clean(_ row: String) -> String {
        let kept = row.unicodeScalars.filter { !($0.properties.generalCategory == .format || (0x064B...0x0652).contains($0.value) || $0.value == 0x0640) }
        let text = String(String.UnicodeScalarView(kept)).map { character -> String in
            if let latin = lookAlikes[character] { return String(latin) }
            if "‐‑‒–—−".contains(character) { return "-" }
            if character == "ى" { return "ي" }
            if character == "ة" { return "ه" }
            if "أإآ".contains(character) { return "ا" }
            if character.isNumber, !character.isASCII, let digit = character.wholeNumberValue, digit < 10 { return String(digit) }
            return String(character)
        }.joined()
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
