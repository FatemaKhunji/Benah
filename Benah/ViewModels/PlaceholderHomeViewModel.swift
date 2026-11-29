// PlaceholderHomeViewModel.swift
// View model for the temporary Home tab. It is also the EXAMPLE of the MVVM
// pattern for the team: copy its shape for your own screens.
//
// The real Home screen is task H1 (Fatima Alrafai); she can rename / replace this.
//
// 📘 Learning note: what goes where
//   View (PlaceholderHomeView)       → draws `state`, calls `start()` in `.task`
//   ViewModel (this file)            → listens to Firestore, keeps `state` up to date
//   Services (session.store, session.notifications) → actually talk to Firebase

import Foundation
import Observation

@Observable
@MainActor
final class PlaceholderHomeViewModel {
    private(set) var jamiyas: LoadState<[Jamiya]> = .loading
    private(set) var unreadCount = 0

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    /// Starts live updates. Call from the view's `.task { }`: it stops by itself when
    /// the screen goes away, because SwiftUI cancels the task.
    func start() async {
        guard let uid = session.userId else { return }
        async let a: Void = listenJamiyas(uid)
        async let b: Void = listenUnread(uid)
        _ = await (a, b)
    }

    private func listenJamiyas(_ uid: String) async {
        do {
            let stream = session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                              whereArray: "memberIds", contains: uid)
            for try await items in stream {
                jamiyas = .from(items.sorted { $0.createdAt > $1.createdAt })
            }
        } catch {
            jamiyas = .failed(error.localizedDescription)
        }
    }

    private func listenUnread(_ uid: String) async {
        do {
            for try await items in session.notifications.listen(for: uid) {
                unreadCount = items.filter { !$0.isRead }.count
            }
        } catch {
            session.lastError = error.localizedDescription
        }
    }
}
