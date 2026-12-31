// DataStore.swift
//
// 📘 Learning note: what is this file?
// The screens need to save and load data, but they should NOT care how the
// database works. So we describe what a data store can do in a `protocol` (a list
// of required functions), and FirestoreDataStore does it with Firebase Cloud
// Firestore. Screens only ever talk to `DataStore`.
//
// Firestore organises data like folders and files:
//   collection "users"  →  document "abc123"  →  fields { firstName: "…", … }
// A *path* is just the address: "users/abc123", "users/abc123/people/p1".

import Foundation

protocol DataStore: AnyObject, Sendable {
    /// Read one document, or nil if it doesn't exist.
    func get<T: Codable & Sendable>(_ type: T.Type, at path: String) async throws -> T?

    /// Create or replace one document.
    func set<T: Codable & Sendable>(_ value: T, at path: String) async throws

    /// Delete one document.
    func delete(at path: String) async throws

    /// Read every document in a collection, optionally only those where the array
    /// field `field` contains `value` (e.g. jamiyas where memberIds contains my id).
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                     whereArray field: String?, contains value: String?) async throws -> [T]
    
    /// Read every document in a collection where the field `field` equals `value`
    /// (e.g. payments where payerId is my id).
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                     whereField field: String, equals value: String) async throws -> [T]
    
    /// Like `list`, but keeps sending a fresh array every time the data changes.
    /// Use it with `for try await items in store.listen(…)` in a `.task { }`.
    func listen<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                       whereArray field: String?, contains value: String?) -> AsyncThrowingStream<[T], Error>

    /// One document, live: sends nil while it doesn't exist (or after it is deleted).
    func listen<T: Codable & Sendable>(_ type: T.Type, at path: String) -> AsyncThrowingStream<T?, Error>

    /// A new random id for a document you are about to create.
    func newId() -> String

    /// How many documents are in `collection`, or only those where `field == value`.
    /// Counted on the server: the documents themselves are never downloaded, and
    /// 1,000 counted documents cost about one read (works on the free Spark plan).
    func count(in collection: String, whereField field: String?, equals value: String?) async throws -> Int
    /// How many documents have `dateField` in [from, to). Counted on the server (see above).
    func count(in collection: String, dateField: String, from: Date, to: Date) async throws -> Int

    /// Creates a new document. Its `createdAt` field (if any) is set by the server's
    /// clock, so a phone with the wrong time can't put it out of order.
    func create<T: Codable & Sendable>(_ value: T, at path: String) async throws

    /// Reads the newest copy, lets `change` edit it, and saves it as ONE transaction.
    /// If someone else saves the same document in between, Firestore runs `change`
    /// again on their newer copy, so neither change is lost. Throws
    /// `DataStoreError.notFound` if the document doesn't exist, or whatever `change`
    /// throws (then nothing is saved). Returns the saved copy.
    ///
    /// 📘 Learning note: `change` may run more than once, so it must only edit the
    /// value it is given (no notifications or other saves inside it).
    func update<T: Codable & Sendable>(_ type: T.Type, at path: String,
                                       _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T

    /// Like `update`, and in the SAME transaction also creates the document `extra`
    /// (its `createdAt` gets the server's clock). Both are saved or neither is, e.g. a
    /// Qattah payment and its receipt: the person can't end up "paid" without one.
    func update<T: Codable & Sendable>(_ type: T.Type, at path: String, alsoCreating extra: BatchWrite,
                                       _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T
    /// Two documents in one transaction: both change, or neither. Returns the first one.
    @discardableResult
    func updateTogether<A: Codable & Sendable, B: Codable & Sendable>(
        _ first: A.Type, at firstPath: String, _ second: B.Type, at secondPath: String,
        _ change: @escaping @Sendable (inout A, inout B) throws -> Void) async throws -> A

    /// Writes several documents in ONE batch: all are saved or none is. Each listed
    /// `serverTimeFields` field (and `createdAt`) gets the server's clock, the same moment
    /// for every document, so the rules can check one against another.
    func writeTogether(_ writes: [BatchWrite]) async throws
}

/// One document of a `writeTogether` batch (replaces the document if it exists).
struct BatchWrite: @unchecked Sendable {
    let path: String
    let value: any Encodable
    var serverTimeFields: [String] = []
    /// true: only the fields in `value` are written; the rest of the document stays.
    var merge = false
}

enum DataStoreError: LocalizedError {
    case notFound
    var errorDescription: String? { "This item no longer exists." }
}

extension DataStore {
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String) async throws -> [T] {
        try await list(type, in: collection, whereArray: nil, contains: nil)
    }

    func listen<T: Codable & Sendable>(_ type: T.Type, in collection: String) -> AsyncThrowingStream<[T], Error> {
        listen(type, in: collection, whereArray: nil, contains: nil)
    }

    func count(in collection: String) async throws -> Int {
        try await count(in: collection, whereField: nil, equals: nil)
    }

    func newId() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(20).lowercased()
    }
}

/// Which modules someone has already used, worked out from the groups they are in.
/// An invitation they haven't answered doesn't count, and neither does a split someone else
/// added them to until they pay.
enum ModuleUse {
    static func used(by userId: String, among modules: Set<Module>, store: DataStore) async -> Set<Module> {
        var used: Set<Module> = []
        if modules.contains(.jamiya) {
            let jamiyas = (try? await store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                                 whereArray: "memberIds", contains: userId)) ?? []
            if jamiyas.contains(where: { isUsing($0, userId) }) { used.insert(.jamiya) }
        }
        if modules.contains(.lammah) {
            let lammahs = (try? await store.list(Lammah.self, in: FirestorePath.lammahs,
                                                 whereArray: "participantIds", contains: userId)) ?? []
            if lammahs.contains(where: { isUsing($0, userId) }) { used.insert(.lammah) }
        }
        if modules.contains(.qattah) {
            let qattahs = (try? await store.list(Qattah.self, in: FirestorePath.qattahs,
                                                 whereArray: "participantIds", contains: userId)) ?? []
            if qattahs.contains(where: { isUsing($0, userId) }) { used.insert(.qattah) }
        }
        return used
    }

    static func isUsing(_ jamiya: Jamiya, _ userId: String) -> Bool {
        jamiya.memberIds.contains(userId) && !(jamiya.invitedIds ?? []).contains(userId)
    }

    static func isUsing(_ lammah: Lammah, _ userId: String) -> Bool {
        lammah.memberIds.contains(userId)
    }

    static func isUsing(_ qattah: Qattah, _ userId: String) -> Bool {
        if qattah.hostId == userId || (qattah.paid[userId] ?? .zero) > .zero { return true }
        return qattah.isCollection && qattah.participantIds.contains(userId) && !qattah.invitedIds.contains(userId)
    }
}

/// Every Firestore address in one place, so a typo can't create a stray collection.
enum FirestorePath {
    static let users = "users"
    static func user(_ id: String) -> String { "users/\(id)" }
    static func people(of userId: String) -> String { "users/\(userId)/people" }
    static func savedGroups(of userId: String) -> String { "users/\(userId)/savedGroups" }
    static func notifications(of userId: String) -> String { "users/\(userId)/notifications" }
    /// An open report about someone (ReportHold), and accounts deleted in the last 30 days.
    static let reportHolds = "reportHolds"
    static func reportHold(_ reportId: String) -> String { "reportHolds/\(reportId)" }
    static let groupHolds = "groupHolds"
    static func groupHold(_ groupId: String) -> String { "groupHolds/\(groupId)" }
    static let deletedAccounts = "deletedAccounts"
    static func deletedAccount(_ userId: String) -> String { "deletedAccounts/\(userId)" }

    /// Join code (without the dash) → which group it opens. See JoinCode.
    static func joinCode(_ code: String) -> String { "joinCodes/\(code)" }
    /// Phone number (8 local digits) → user id, to match phone contacts without reading every profile.
    static func phoneIndex(_ digits: String) -> String { "phoneIndex/\(digits)" }
    static func inviteReminder(_ jamiyaId: String, _ memberId: String) -> String {
        "jamiyas/\(jamiyaId)/inviteReminders/\(memberId)"
    }
    static func paymentReminders(of jamiyaId: String) -> String { "jamiyas/\(jamiyaId)/paymentReminders" }
    static func paymentReminder(_ jamiyaId: String, _ memberId: String) -> String {
        "\(paymentReminders(of: jamiyaId))/\(memberId)"
    }
    static func device(_ userId: String, _ deviceId: String) -> String { "users/\(userId)/devices/\(deviceId)" }
    /// Phone number (8 local digits) → the email that number logs in with. See LoginEmailEntry.
    static func loginEmail(_ digits: String) -> String { "loginEmails/\(digits)" }

    static let jamiyas = "jamiyas"
    static func swapRequests(of jamiyaId: String) -> String { "jamiyas/\(jamiyaId)/swapRequests" }
    static func paymentProof(_ jamiyaId: String, _ paymentId: String) -> String {
        "jamiyas/\(jamiyaId)/paymentProofs/\(paymentId)"
    }
    static func qattahPaymentProof(_ qattahId: String, _ paymentId: String) -> String {
        "qattahs/\(qattahId)/paymentProofs/\(paymentId)"
    }
    static func qattahReminders(of qattahId: String) -> String { "qattahs/\(qattahId)/paymentReminders" }
    static let lammahs = "lammahs"
    static let qattahs = "qattahs"
    static let joinRequests = "joinRequests"
    static let payments = "payments"
    static let reports = "reports"
    static let admins = "admins"
    static func admin(_ userId: String) -> String { "admins/\(userId)" }
    /// Private reason for a restriction (task X3): only that member and administrators read it.
    static func restriction(_ userId: String) -> String { "restrictions/\(userId)" }
    /// A group an administrator put under review (nobody new can join it for now).
    static func groupReview(_ groupId: String) -> String { "groupReviews/\(groupId)" }
    /// One line per administrator action (AdminAction), newest read in Manage.
    static let adminLog = "adminLog"
    /// appConfig/features → FeatureStatus (which features an admin paused).
    static let featureStatus = "appConfig/features"
    static let announcements = "announcements"
}
