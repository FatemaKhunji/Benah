// QattahReminder.swift
// When the host last reminded one person to pay (like Jam'iya's PaymentReminder). Each person
// has their own hour, so reminding Sara doesn't stop the host from reminding Ali.
//
// Firestore path:
//   qattahs/{qattahId}/paymentReminders/{memberId} → QattahReminder

import Foundation

struct QattahReminder: Codable, Identifiable, Sendable {
    /// The person reminded.
    var id: String
    /// The server's clock (the rules check it).
    var lastSentAt: Date
    var sentBy: String
}
