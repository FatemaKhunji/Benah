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

    /// True if the PIN is right. A wrong try is counted (see `triesLeft`).
    static func check(_ pin: String, for uid: String) -> Bool {
        guard let saved = load(uid), saved.count > 16 else { return false }
        let ok = hash(pin, salt: saved.prefix(16)) == saved.dropFirst(16)
        UserDefaults.standard.set(ok ? 0 : fails(uid) + 1, forKey: failsKey(uid))
        return ok
    }

    static func triesLeft(for uid: String) -> Int { max(0, maxTries - fails(uid)) }

    static func remove(for uid: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: uid,
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: failsKey(uid))
        UserDefaults.standard.removeObject(forKey: lengthKey(uid))
    }

    // MARK: Private

    private static func failsKey(_ uid: String) -> String { "benahPIN.fails.\(uid)" }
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
