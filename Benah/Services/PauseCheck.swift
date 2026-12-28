// PauseCheck.swift
// Task X5 (Sarah Aljannusani): before creating or joining, check Manage → Emergency
// controls, so a member gets a clear message instead of "permission denied".
// The Firestore rules check the same thing (function paused), so this isn't the lock.

import Foundation

enum PauseCheck {
    struct Paused: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Throws `Paused` with the reason when this action is stopped for this member now.
    static func ensureAllowed(_ module: Module, _ action: PauseAction, me: AppUser, store: DataStore,
                              now: Date = .now) async throws {
        guard let status = try? await store.get(FeatureStatus.self, at: FirestorePath.featureStatus),
              status.blocks(module, action, accountCreatedAt: me.createdAt, now: now) else { return }
        throw Paused(message: message(status.pause(module), module: module, action: action))
    }

    /// "Creating Jam'iyas is paused until 6:00 PM. We're fixing a problem."
    static func message(_ pause: ModulePause?, module: Module, action: PauseAction) -> String {
        let what = action == .create ? "Creating \(module.pluralName)" : "Joining \(module.pluralName)"
        let until = pause?.until.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? " for now"
        let why = pause?.note ?? pause?.reason.defaultNote ?? PauseReason.technical.defaultNote
        let newOnly = pause?.onlyNewAccounts == true ? " for new accounts" : ""
        return "\(what) is paused\(newOnly)\(until). \(why) Your groups and payments work as usual."
    }
}
