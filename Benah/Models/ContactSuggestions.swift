// ContactSuggestions.swift
// Finding contacts while you type a name or a number (Qattah → Add people). Everything is
// compared on the phone: names and numbers from your contacts are never uploaded.

import Foundation

enum ContactSuggestions {
    /// The contacts that fit what was typed, best first. A contact with two numbers is there
    /// twice, once per number. Nothing for a full number: there is nothing left to suggest.
    static func matching(_ typed: String, in contacts: [PhoneContact], most: Int = 12) -> [PhoneContact] {
        NumberEntry.isName(typed) ? byName(typed, contacts, most) : byNumber(typed, contacts, most)
    }

    /// Every typed word starts a word of the name: "sa al" finds "Sara Ali".
    private static func byName(_ typed: String, _ contacts: [PhoneContact], _ most: Int) -> [PhoneContact] {
        let wanted = words(typed)
        guard !wanted.isEmpty else { return [] }
        let found = contacts.filter { contact in
            let name = words(contact.name)
            return wanted.allSatisfy { part in name.contains { $0.hasPrefix(part) } }
        }
        // First names before surnames; otherwise A–Z, as they came.
        let first = found.filter { words($0.name).first?.hasPrefix(wanted[0]) == true }
        let ids = Set(first.map(\.id))
        return Array((first + found.filter { !ids.contains($0.id) }).prefix(most))
    }

    private static func byNumber(_ typed: String, _ contacts: [PhoneContact], _ most: Int) -> [PhoneContact] {
        let digits = NumberEntry.localDigits(typed)
        guard (2..<8).contains(digits.count) else { return [] } // one digit would match nearly everyone
        let first = contacts.filter { $0.phone.hasPrefix(digits) }
        let others = contacts.filter { !$0.phone.hasPrefix(digits) && $0.phone.contains(digits) }
        return Array((first + others).prefix(most))
    }

    /// Lowercase and without accents, so "Zoë" is found by "zoe".
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

/// What may stand in the field that takes a name or a mobile number.
enum NumberEntry {
    static func isName(_ text: String) -> Bool { text.contains(where: \.isLetter) }

    /// A name stays as typed; anything else is a number, so only its digits stay.
    static func clean(_ typed: String) -> String {
        isName(typed) ? String(typed.prefix(60)) : PhoneTyping.clean(typed)
    }

    /// The number without Bahrain's code: "97339123456" → "39123456". Empty for a name.
    static func localDigits(_ text: String) -> String {
        guard !isName(text) else { return "" }
        let digits = PhoneTyping.clean(text)
        for code in ["00973", "973"] where digits.hasPrefix(code) { return String(digits.dropFirst(code.count)) }
        return digits
    }

    static func isFullNumber(_ text: String) -> Bool { localDigits(text).count == 8 }
}
