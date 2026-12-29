// MoneyInput.swift
// Turning what someone types ("12.5") into Money and back.
// Used by the Qattah setup and contribute screens (Ghufran Shehab).

import Foundation

extension Money {
    /// "12.5" → BHD 12.500. Returns nil for empty text, anything that isn't a plain number
    /// ("12abc", "-5"), and amounts over BHD 1,000,000.
    /// A comma is accepted as the decimal mark too ("12,5").
    init?(text: String) {
        let cleaned = text
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Checked first: Decimal reads "12abc" as 12.
        guard cleaned.range(of: "^(\\d+\\.?\\d*|\\.\\d+)$", options: .regularExpression) != nil,
              let dinars = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")),
              dinars <= 1_000_000 else { return nil } // larger numbers would overflow the maths
        var thousandths = dinars * 1000
        var rounded = Decimal()
        NSDecimalRound(&rounded, &thousandths, 0, .plain)
        self.init(fils: NSDecimalNumber(decimal: rounded).intValue)
    }

    /// BHD 50.000 → "50.000" (no currency), for putting back into a text field.
    var plainText: String { "\(fils / 1000).\(String(format: "%03ld", fils % 1000))" }
}

/// What may stand in a money field: digits, one dot and three decimals.
enum MoneyTyping {
    /// Enough for the largest Qattah (10,000) and one more, so the "too much" note can show.
    static let mostDigits = 5
    static let decimals = 3

    /// Cleans what was typed or pasted: "BHD 1,234.5" → "1234.5", "٢٫٥" → "2.5", "abc" → "".
    static func clean(_ typed: String) -> String {
        var text = ""
        for character in typed {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                text += String(digit) // Arabic digits become 0–9
            } else if character == "." || character == "٫" {
                text += "."
            } else if character == "," {
                text += ","
            }
        }
        // "1,234.5" has thousands; "12,5" uses the comma as its dot.
        text = text.contains(".") ? text.replacingOccurrences(of: ",", with: "")
                                  : text.replacingOccurrences(of: ",", with: ".")
        guard let dot = text.firstIndex(of: ".") else { return whole(text) }
        let after = text[text.index(after: dot)...].filter { $0 != "." }.prefix(decimals)
        let before = whole(String(text[..<dot]))
        return (before.isEmpty ? "0" : before) + "." + after
    }

    /// No zeros in front ("007" → "7"), and not too long.
    private static func whole(_ digits: String) -> String {
        let trimmed = digits.drop { $0 == "0" }
        return trimmed.isEmpty ? (digits.isEmpty ? "" : "0") : String(trimmed.prefix(mostDigits))
    }
}

/// What may stand in the mobile number field: digits only, 8 of them, or more when the
/// number was pasted with Bahrain's code ("+973 3912 3456").
enum PhoneTyping {
    static func clean(_ typed: String) -> String {
        let digits = typed.compactMap { character -> String? in
            guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
            return String(digit)
        }.joined()
        let longest = digits.hasPrefix("00973") ? 13 : digits.hasPrefix("973") ? 11 : 8
        return String(digits.prefix(longest))
    }
}
