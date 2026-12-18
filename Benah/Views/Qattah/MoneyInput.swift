// MoneyInput.swift
// Turning what someone types ("12.5") into Money and back.
// Used by the Qattah setup and contribute screens (Ghufran Shehab).

import Foundation

extension Money {
    /// "12.5" → BHD 12.500. Returns nil for empty or invalid text, negative amounts and
    /// amounts over BHD 1,000,000.
    /// A comma is accepted as the decimal mark too ("12,5").
    init?(text: String) {
        let cleaned = text
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let dinars = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")),
              dinars >= 0,
              dinars <= 1_000_000 else { return nil } // larger numbers would overflow the maths
        var thousandths = dinars * 1000
        var rounded = Decimal()
        NSDecimalRound(&rounded, &thousandths, 0, .plain)
        self.init(fils: NSDecimalNumber(decimal: rounded).intValue)
    }

    /// BHD 50.000 → "50.000" (no currency), for putting back into a text field.
    var plainText: String { "\(fils / 1000).\(String(format: "%03ld", fils % 1000))" }
}
