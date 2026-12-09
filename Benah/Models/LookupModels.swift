// LookupModels.swift
// Small lookup documents that let someone find a group or a person without being
// able to read every group or every profile (see firebase/firestore.rules).
//
//   joinCodes/{code}      → which group a join code opens (code without the dash, e.g. "J7K2Q9")
//   phoneIndex/{digits}   → which user owns an 8-digit Bahrain number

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
