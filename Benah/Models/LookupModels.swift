// LookupModels.swift
// Small lookup documents that let someone find a group or a person without being
// able to read every group or every profile (see firebase/firestore.rules).
//
//   joinCodes/{code}      → which group a join code opens (code without the dash, e.g. "J7K2Q9")
//   phoneIndex/{digits}   → which user owns an 8-digit Bahrain number
//   loginEmails/{digits}  → the email a number logs in with, once the user adds one.
//                           Readable before sign-in (that's what lets "number + password"
//                           keep working after the email takes over), so it holds only
//                           the user id and email.

import Foundation

struct JoinCode: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var module: Module
    var groupId: String
    var hostId: String
}

struct PhoneIndexEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var userId: String
}

struct LoginEmailEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var userId: String
    var email: String
    /// The email the account logs in with until the new `email` link is opened (nil if none).
    var previousEmail: String? = nil
}
