// AgreementMemory.swift
// The rules someone agreed to (Jam'iya, Lammah, Qattah), kept on this phone per account, so
// they aren't asked again when the profile couldn't be saved or lost the dates.

import Foundation

struct AgreementMemory {
    var defaults: UserDefaults = .standard

    private func key(_ module: Module, _ userId: String) -> String { "termsAcceptedAt.\(module.rawValue).\(userId)" }

    func remember(_ user: AppUser) {
        for module in Module.allCases {
            if let date = user.termsDate(for: module) { defaults.set(date, forKey: key(module, user.id)) }
        }
    }

    /// The profile, with what this phone remembers and the profile doesn't have.
    func filled(_ user: AppUser) -> AppUser {
        var known = user
        for module in Module.allCases where !user.hasAcceptedTerms(for: module) {
            if let date = defaults.object(forKey: key(module, user.id)) as? Date { known.acceptTerms(for: module, at: date) }
        }
        return known
    }
}
