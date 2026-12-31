// BenahPIN.swift
// The Benah PIN: a 4-digit code the person chooses to open Benah, instead of the iPhone's
// passcode. It is saved on this phone only, one per account.
//
// 📘 Learning note: never save the PIN itself
// We save a "hash": a scrambled value made from the PIN plus a random "salt". To check a
// PIN, we scramble what was typed the same way and compare. Nobody can read the PIN back,
// not even from the Keychain, which is the phone's safe place for secrets.

import Foundation
import CryptoKit
import Security

enum BenahPIN {
    static let maxTries = 5
    /// How long the PIN is paused after 5 wrong tries.
    static let pauseSeconds: TimeInterval = 60
    private static let service = "benah.pin"

    static func hasPIN(for uid: String) -> Bool { load(uid) != nil }
    /// 4 or 6, as the person chose.
    static func length(for uid: String) -> Int {
        UserDefaults.standard.integer(forKey: lengthKey(uid)) == 6 ? 6 : 4
    }

    static func set(_ pin: String, for uid: String) {
        remove(for: uid)
        let salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: uid,
            kSecValueData as String: salt + hash(pin, salt: salt),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        SecItemAdd(item as CFDictionary, nil)
        UserDefaults.standard.set(pin.count, forKey: lengthKey(uid))
        UserDefaults.standard.set(0, forKey: failsKey(uid))
    }

    /// True if the PIN is right. A wrong try is counted. After 5 wrong tries the PIN is
    /// paused for a minute (nothing is deleted and nobody is signed out).
    static func check(_ pin: String, for uid: String) -> Bool {
        guard pausedMessage(for: uid) == nil else { return false }
        guard let saved = load(uid), saved.count > 16 else { return false }
        let ok = hash(pin, salt: saved.prefix(16)) == saved.dropFirst(16)
        let count = ok ? 0 : fails(uid) + 1
        if count >= maxTries {
            UserDefaults.standard.set(Date.now.addingTimeInterval(pauseSeconds), forKey: pauseKey(uid))
            UserDefaults.standard.set(0, forKey: failsKey(uid))
        } else {
            UserDefaults.standard.set(count, forKey: failsKey(uid))
        }
        return ok
    }

    /// "Try again in 0:42" while the PIN is paused after too many wrong tries, otherwise nil.
    static func pausedMessage(for uid: String) -> String? {
        guard let until = pausedUntil(for: uid) else { return nil }
        let seconds = Int(until.timeIntervalSinceNow.rounded(.up))
        return "Too many wrong PINs. Try again in \(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    /// When the pause ends, or nil if the PIN isn't paused.
    static func pausedUntil(for uid: String) -> Date? {
        guard let until = UserDefaults.standard.object(forKey: pauseKey(uid)) as? Date, until > .now else { return nil }
        return until
    }
    
    static func triesLeft(for uid: String) -> Int { max(0, maxTries - fails(uid)) }

    /// Forgets the wrong tries and ends a pause (the person proved who they are another way).
    static func clearTries(for uid: String) {
        UserDefaults.standard.removeObject(forKey: failsKey(uid))
        UserDefaults.standard.removeObject(forKey: pauseKey(uid))
    }

    static func remove(for uid: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: uid,
        ]
        SecItemDelete(query as CFDictionary)
        clearTries(for: uid)
        UserDefaults.standard.removeObject(forKey: lengthKey(uid))
    }

    // MARK: Private

    private static func failsKey(_ uid: String) -> String { "benahPIN.fails.\(uid)" }
    private static func pauseKey(_ uid: String) -> String { "benahPIN.pausedUntil.\(uid)" }
    private static func lengthKey(_ uid: String) -> String { "benahPIN.length.\(uid)" }
    private static func fails(_ uid: String) -> Int { UserDefaults.standard.integer(forKey: failsKey(uid)) }

    private static func hash(_ pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }

    private static func load(_ uid: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: uid,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
