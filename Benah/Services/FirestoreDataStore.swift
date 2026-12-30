// FirestoreDataStore.swift
// The real backend: reads and writes Cloud Firestore.
//
// 📘 Learning note
// • `Firestore.Encoder` turns our Codable structs into a dictionary Firestore
//   understands (Date → Timestamp, Money → number of fils).
// • `Firestore.Decoder` does the reverse.
// • The document id is not stored inside the document by Firestore, so after
//   reading we copy `document.documentID` into the "id" field ourselves.
// • Security: who may read or write what is decided by the rules in
//   firebase/firestore.rules, not by this file. The app can *try* anything,
//   and the server refuses what the rules don't allow.

import Foundation
import FirebaseFirestore

final class FirestoreDataStore: DataStore, @unchecked Sendable {
    private let injectedDB: Firestore?
    /// Looked up when first used, because Firebase starts only after launch
    /// (see `AppEnvironment.startFirebase()`), later than this object is made.
    private var db: Firestore { injectedDB ?? Firestore.firestore() }

    init(db: Firestore? = nil) {
        injectedDB = db
    }

    func get<T: Codable & Sendable>(_ type: T.Type, at path: String) async throws -> T? {
        let snapshot = try await db.document(path).getDocument()
        guard snapshot.exists else { return nil }
        return try decode(type, from: snapshot)
    }

    func set<T: Codable & Sendable>(_ value: T, at path: String) async throws {
        let data = try Firestore.Encoder().encode(value)
        try await db.document(path).setData(data)
    }

    func delete(at path: String) async throws {
        try await db.document(path).delete()
    }

    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                     whereArray field: String?, contains value: String?) async throws -> [T] {
        let snapshot = try await query(collection, field, value).getDocuments()
        return snapshot.documents.compactMap { decodeOrLog(type, from: $0) }
    }
    
    func list<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                     whereField field: String, equals value: String) async throws -> [T] {
        let snapshot = try await db.collection(collection).whereField(field, isEqualTo: value).getDocuments()
        return snapshot.documents.compactMap { decodeOrLog(type, from: $0) }
    }

    func listen<T: Codable & Sendable>(_ type: T.Type, in collection: String,
                                       whereArray field: String?, contains value: String?) -> AsyncThrowingStream<[T], Error> {
        AsyncThrowingStream { continuation in
            let registration = query(collection, field, value).addSnapshotListener { [weak self] snapshot, error in
                if let error {
                    continuation.finish(throwing: error)
                    return
                }
                guard let self, let snapshot else { return }
                continuation.yield(snapshot.documents.compactMap { self.decodeOrLog(type, from: $0) })
            }
            // Stop listening when the screen goes away (the `.task` is cancelled).
            continuation.onTermination = { _ in registration.remove() }
        }
    }

    func listen<T: Codable & Sendable>(_ type: T.Type, at path: String) -> AsyncThrowingStream<T?, Error> {
        AsyncThrowingStream { continuation in
            let registration = db.document(path).addSnapshotListener { [weak self] snapshot, error in
                if let error {
                    continuation.finish(throwing: error)
                    return
                }
                guard let self, let snapshot else { return }
                continuation.yield(snapshot.exists ? self.decodeOrLog(type, from: snapshot) : nil)
            }
            continuation.onTermination = { _ in registration.remove() }
        }
    }

    func newId() -> String {
        db.collection("_").document().documentID
    }

    func count(in collection: String, whereField field: String?, equals value: String?) async throws -> Int {
        var query: Query = db.collection(collection)
        if let field, let value { query = query.whereField(field, isEqualTo: value) }
        let snapshot = try await query.count.getAggregation(source: .server)
        return snapshot.count.intValue
    }

    func count(in collection: String, dateField: String, from: Date, to: Date) async throws -> Int {
        let query = db.collection(collection)
            .whereField(dateField, isGreaterThanOrEqualTo: Timestamp(date: from))
            .whereField(dateField, isLessThan: Timestamp(date: to))
        let snapshot = try await query.count.getAggregation(source: .server)
        return snapshot.count.intValue
    }

    func create<T: Codable & Sendable>(_ value: T, at path: String) async throws {
        var data = try Firestore.Encoder().encode(value)
        if data["createdAt"] != nil { data["createdAt"] = FieldValue.serverTimestamp() }
        try await db.document(path).setData(data)
    }

    func writeTogether(_ writes: [BatchWrite]) async throws {
        let batch = db.batch()
        for write in writes {
            var data = try Firestore.Encoder().encode(write.value)
            for field in write.serverTimeFields + ["createdAt"] where data[field] != nil {
                data[field] = FieldValue.serverTimestamp()
            }
            batch.setData(data, forDocument: db.document(write.path), merge: write.merge)
        }
        try await batch.commit()
    }

    func update<T: Codable & Sendable>(_ type: T.Type, at path: String,
                                       _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T {
        try await runUpdate(type, at: path, alsoCreating: nil, change)
    }

    func update<T: Codable & Sendable>(_ type: T.Type, at path: String, alsoCreating extra: BatchWrite,
                                       _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T {
        try await runUpdate(type, at: path, alsoCreating: extra, change)
    }

    func updateTogether<A: Codable & Sendable, B: Codable & Sendable>(
        _ first: A.Type, at firstPath: String, _ second: B.Type, at secondPath: String,
        _ change: @escaping @Sendable (inout A, inout B) throws -> Void) async throws -> A {
        let refA = db.document(firstPath), refB = db.document(secondPath)
        let outcome = TransactionOutcome<A>()
        do {
            _ = try await db.runTransaction { transaction, errorPointer -> Any? in
                do {
                    let snapshotA = try transaction.getDocument(refA), snapshotB = try transaction.getDocument(refB)
                    guard snapshotA.exists, snapshotB.exists else { throw DataStoreError.notFound }
                    let originalA = try self.decode(first, from: snapshotA), originalB = try self.decode(second, from: snapshotB)
                    var a = originalA, b = originalB
                    try change(&a, &b)
                    // Only the changed fields, as in `runUpdate`.
                    let encoder = Firestore.Encoder()
                    let fieldsA = Self.changes(from: try encoder.encode(originalA), to: try encoder.encode(a))
                    let fieldsB = Self.changes(from: try encoder.encode(originalB), to: try encoder.encode(b))
                    if !fieldsA.isEmpty { transaction.updateData(fieldsA, forDocument: refA) }
                    if !fieldsB.isEmpty { transaction.updateData(fieldsB, forDocument: refB) }
                    outcome.value = a
                    outcome.error = nil
                } catch {
                    outcome.error = error
                    errorPointer?.pointee = error as NSError
                }
                return nil
            }
        } catch {
            throw outcome.error ?? error
        }
        if let error = outcome.error { throw error }
        guard let value = outcome.value else { throw DataStoreError.notFound }
        return value
    }

    private func runUpdate<T: Codable & Sendable>(_ type: T.Type, at path: String, alsoCreating extra: BatchWrite?,
                                                  _ change: @escaping @Sendable (inout T) throws -> Void) async throws -> T {
        let ref = db.document(path)
        // Encoded once, outside the transaction (which may run more than once).
        let extraData: [String: Any]? = try extra.map { extra in
            var data = try Firestore.Encoder().encode(extra.value)
            for field in extra.serverTimeFields + ["createdAt"] where data[field] != nil {
                data[field] = FieldValue.serverTimestamp()
            }
            return data
        }
        let extraRef = extra.map { db.document($0.path) }
        let outcome = TransactionOutcome<T>()
        do {
            _ = try await db.runTransaction { transaction, errorPointer -> Any? in
                do {
                    let snapshot = try transaction.getDocument(ref)
                    guard snapshot.exists else { throw DataStoreError.notFound }
                    let original = try self.decode(type, from: snapshot)
                    var value = original
                    try change(&value)
                    // Save only the fields the edit changed. Both copies go through the same
                    // encoder, so a field nobody touched (e.g. a server `createdAt`) compares
                    // equal and is never re-written; the rules see exactly what changed.
                    let before = try Firestore.Encoder().encode(original)
                    let after = try Firestore.Encoder().encode(value)
                    let fields = Self.changes(from: before, to: after)
                    if !fields.isEmpty { transaction.updateData(fields, forDocument: ref) }
                    if let extraData, let extraRef { transaction.setData(extraData, forDocument: extraRef) }
                    outcome.value = value
                    outcome.error = nil
                } catch {
                    // Stops the transaction without saving; rethrown below as it was.
                    outcome.error = error
                    errorPointer?.pointee = error as NSError
                }
                return nil
            }
        } catch {
            throw outcome.error ?? error
        }
        if let error = outcome.error { throw error }
        guard let value = outcome.value else { throw DataStoreError.notFound }
        return value
    }

    // MARK: - Helpers

    private static func same(_ a: Any?, _ b: Any) -> Bool {
        guard let a else { return false }
        return (a as AnyObject).isEqual(b as AnyObject)
    }

    /// The smallest update that turns `before` into `after`.
    ///
    /// 📘 Learning note: why so narrow?
    /// If two members save at the same moment, Firestore checks the security rules against
    /// the NEWEST copy. A write that re-sends a whole map or list would look like it erases
    /// the other member's entry, and the rules refuse it. So:
    ///  • maps (turns, payments): only the entries that changed, e.g. `turns.<my id>`, and inside
    ///    an entry only its changed fields, e.g. `payments.<id>.status` (re-sending a saved date
    ///    can shift it by a microsecond, which the rules see as a change)
    ///  • lists that only grew / only shrank (memberIds, invitedIds): arrayUnion / arrayRemove
    /// Then a write made at the same moment as someone else's just retries and succeeds.
    static func changes(from before: [String: Any], to after: [String: Any]) -> [AnyHashable: Any] {
        changes(from: before, to: after, under: [])
    }

    private static func changes(from before: [String: Any], to after: [String: Any],
                                under parent: [String]) -> [AnyHashable: Any] {
        var fields: [AnyHashable: Any] = [:]
        for (key, newValue) in after where !same(before[key], newValue) {
            let path = parent + [key]
            // A top-level map that isn't saved yet counts as empty, so two people's first entries
            // don't erase each other.
            let isNewMap = parent.isEmpty && before[key] == nil && (newValue as? [String: Any])?.isEmpty == false
            if let new = newValue as? [String: Any], let old = (isNewMap ? [:] : before[key]) as? [String: Any] {
                fields.merge(changes(from: old, to: new, under: path)) { $1 }
            } else if let old = before[key] as? [Any], let new = newValue as? [Any] {
                let oldItems = old as NSArray, newItems = new as NSArray
                let added = new.filter { !oldItems.contains($0) }
                let removed = old.filter { !newItems.contains($0) }
                let onlyAdds = removed.isEmpty && Array(new.prefix(old.count)).elementsEqual(old, by: { same($0, $1) })
                if onlyAdds, !added.isEmpty, Set(new.map { "\($0)" }).count == new.count {
                    fields[FieldPath(path)] = FieldValue.arrayUnion(added)
                } else if added.isEmpty, !removed.isEmpty, Set(old.map { "\($0)" }).count == old.count {
                    fields[FieldPath(path)] = FieldValue.arrayRemove(removed)
                } else {
                    fields[FieldPath(path)] = newValue
                }
            } else {
                fields[FieldPath(path)] = newValue
            }
        }
        for key in before.keys where after[key] == nil { fields[FieldPath(parent + [key])] = FieldValue.delete() }
        return fields
    }

    private func query(_ collection: String, _ field: String?, _ value: String?) -> Query {
        let ref = db.collection(collection)
        if let field, let value {
            return ref.whereField(field, arrayContains: value)
        }
        return ref
    }

    /// A document that doesn't match the model is skipped, but never silently: the
    /// console says which one and why, so a schema mismatch can't pass for an empty list.
    private func decodeOrLog<T: Decodable>(_ type: T.Type, from snapshot: DocumentSnapshot) -> T? {
        do {
            return try decode(type, from: snapshot)
        } catch {
            print("⚠️ Firestore: could not read \(snapshot.reference.path) as \(T.self): \(error)")
            return nil
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from snapshot: DocumentSnapshot) throws -> T {
        // `.estimate`: a server time that hasn't come back yet reads as the local time
        // instead of nil, so a brand-new document shows up straight away.
        var data = snapshot.data(with: .estimate) ?? [:]
        data["id"] = snapshot.documentID
        return try Firestore.Decoder().decode(type, from: data)
    }
}

/// Carries the result out of a Firestore transaction (its block may run several times).
private final class TransactionOutcome<T>: @unchecked Sendable {
    var value: T?
    var error: Error?
}
