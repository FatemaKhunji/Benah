// NotificationService.swift
// The ONE way everybody on the team creates in-app notifications (task F7).
//
// 📘 Learning note
// A notification is just a document in users/{uid}/notifications. Sending one =
// writing a document into the other person's folder. Their Home screen is
// listening to that folder, so the bell badge updates within a second.
//
// Examples (from any view model):
//
//   try await session.notifications.send(
//       to: [hostId],
//       kind: .joinRequest, module: .jamiya,
//       title: "\(me.fullName) wants to join \(jamiya.name)",
//       body: "Review the request to let them in.",
//       groupId: jamiya.id, referenceId: request.id)
//
//   for try await items in session.notifications.listen(for: uid) { … }   // the list screen (H2)
//   try await session.notifications.markAllRead(for: uid)

import Foundation

@MainActor
final class NotificationService {
    private let store: DataStore

    init(store: DataStore) {
        self.store = store
    }

    /// Creates one notification for each person in `userIds`.
    func send(to userIds: [String],
              kind: AppNotification.Kind,
              module: Module?,
              title: String,
              body: String,
              groupId: String? = nil,
              referenceId: String? = nil,
              from senderId: String? = nil,
              event: JamiyaEvent? = nil) async throws {
        var failure: Error?
        for userId in Set(userIds) {
            let notification = AppNotification(id: store.newId(), kind: kind, module: module,
                                               title: title, body: body,
                                               groupId: groupId, referenceId: referenceId,
                                               fromUserId: senderId, event: event?.rawValue)
            // One person's failure doesn't stop the others from being told.
            do { try await create(notification, for: userId) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    /// The rules read the group to check that both people are in it. While someone else is
    /// saving that group at the same moment, the read can time out and the notification is
    /// refused, so it's tried again shortly after. Same id each time: never sent twice.
    private func create(_ notification: AppNotification, for userId: String) async throws {
        for delay in [0.3, 1.0] {
            do {
                return try await store.create(notification, at: path(userId, notification.id))
            } catch let error as NSError where error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                try await Task.sleep(for: .seconds(delay))
            }
        }
        try await store.create(notification, at: path(userId, notification.id))
    }

    /// Where a notification document lives (for batched writes).
    static func path(_ userId: String, _ id: String) -> String {
        "\(FirestorePath.notifications(of: userId))/\(id)"
    }

    /// Live list for the signed-in user, newest first.
    func listen(for userId: String) -> AsyncThrowingStream<[AppNotification], Error> {
        let source = store.listen(AppNotification.self, in: FirestorePath.notifications(of: userId))
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await items in source {
                        continuation.yield(items.sorted { $0.createdAt > $1.createdAt })
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func markRead(_ notification: AppNotification, for userId: String) async throws {
        guard !notification.isRead else { return }
        var updated = notification
        updated.isRead = true
        try await store.set(updated, at: path(userId, notification.id))
    }

    func markAllRead(for userId: String) async throws {
        let all = try await store.list(AppNotification.self, in: FirestorePath.notifications(of: userId))
        // Together, so a long list doesn't wait for one at a time.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for notification in all where !notification.isRead {
                group.addTask { try await self.markRead(notification, for: userId) }
            }
            try await group.waitForAll()
        }
    }

    /// Removes these notifications from the person's list for good.
    func delete(_ ids: [String], for userId: String) async throws {
        let store = store
        let paths = ids.map { path(userId, $0) }
        // Together, so deleting a long list doesn't wait for one at a time.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for path in paths {
                group.addTask { try await store.delete(at: path) }
            }
            try await group.waitForAll()
        }
    }

    private func path(_ userId: String, _ id: String) -> String {
        "\(FirestorePath.notifications(of: userId))/\(id)"
    }
}
