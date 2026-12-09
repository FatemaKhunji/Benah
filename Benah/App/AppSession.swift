// AppSession.swift
// The shared state of the whole app: which backend we use, who is signed in, and
// their profile.
//
// 📘 Learning note: @Observable
// `@Observable` (iOS 17) makes SwiftUI watch this object. When `currentUser`
// changes, every screen that reads `session.currentUser` redraws by itself.
// We create ONE AppSession in BenahApp and hand it to every screen with
// `.environment(session)`. A screen gets it back with:
//
//   @Environment(AppSession.self) private var session

import Foundation
import Observation

@Observable
@MainActor
final class AppSession {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn
    }

    let backend: Backend
    let store: DataStore
    let auth: AuthService
    let analytics: AnalyticsService
    let imageUploader: ImageUploadService
    /// The shared API for in-app notifications (see Services/NotificationService.swift).
    let notifications: NotificationService

    private(set) var state: State = .loading
    private(set) var currentUser: AppUser?
    var lastError: String?

    init(backend: Backend,
         store: DataStore,
         auth: AuthService,
         analytics: AnalyticsService = ConsoleAnalyticsService(),
         imageUploader: ImageUploadService = LocalImageUploadService()) {
        self.backend = backend
        self.store = store
        self.auth = auth
        self.analytics = analytics
        self.imageUploader = imageUploader
        self.notifications = NotificationService(store: store)
    }

    /// Builds the right session for the chosen backend.
    static func make(for backend: Backend) -> AppSession {
        switch backend {
        case .firebase:
            AppSession(backend: .firebase,
                       store: FirestoreDataStore(),
                       auth: FirebaseAuthService(),
                       analytics: FirebaseAnalyticsService(),
                       imageUploader: makeImageUploader())
        case .sample:
            // Switch accounts: keep ONE of the three auth lines below active (no // in front).
            AppSession(backend: .sample, store: SampleDataStore(),
                       // Real app flow (default): starts signed out → splash, onboarding,
                       // sign-up / log-in, and remembers who logged in (tasks A1–A4).
                       auth: SampleAuthService(),
                       // Fatima Ahmed: always opens signed in, with all the sample groups.
                       // auth: SampleAuthService(signedInAs: SampleData.fatima.id),
                       // New account: always opens signed in, with no groups.
                       // auth: SampleAuthService(signedInAs: SampleData.newAccount.id),
                       imageUploader: makeImageUploader())
        }
    }

    /// Real Cloudinary uploads once Cloudinary.plist is added; until then photos stay on the phone.
    private static func makeImageUploader() -> ImageUploadService {
        if CloudinaryConfig.load() != nil {
            return CloudinaryUploadService()
        }
        return LocalImageUploadService()
    }

    /// A session with sample data, signed in as Fatima. Use it in #Preview.
    static var preview: AppSession {
        let session = AppSession(backend: .sample, store: SampleDataStore(), auth: SampleAuthService())
        session.currentUser = SampleData.fatima
        session.state = .signedIn
        return session
    }

    // MARK: - Lifecycle

    /// Called when the app starts: are we already signed in from last time?
    func restore() async {
        guard let uid = auth.currentUserId else {
            state = .signedOut
            return
        }
        await loadProfile(uid: uid)
    }

    /// After a successful code check. Loads the profile, or marks the user as new
    /// (RootView then shows "Nice to meet you", see `needsProfile`).
    func didSignIn(uid: String) async {
        await loadProfile(uid: uid)
    }

    /// Creates or updates the signed-in user's profile document.
    func saveProfile(_ user: AppUser) async throws {
        try await store.set(user, at: FirestorePath.user(user.id))
        // Lets people who have this number in their contacts invite this user.
        let digits = PhoneContacts.normalise(user.phone)
        if digits.count == 8 {
            try? await store.set(PhoneIndexEntry(id: digits, userId: user.id), at: FirestorePath.phoneIndex(digits))
        }
        currentUser = user
        state = .signedIn
    }

    // MARK: - Password and email login

    /// Number + password. Tries the email the number logs in with (if the user added one),
    /// then the hidden address, so it works before and after the email link is opened.
    func logIn(phone: String, password: String) async throws -> String {
        let digits = PhoneFormat.digits(phone)
        if let entry = try? await store.get(LoginEmailEntry.self, at: FirestorePath.loginEmail(digits)),
           let uid = try? await auth.signIn(email: entry.email, password: password) {
            return uid
        }
        return try await auth.signIn(phone: digits, password: password)
    }

    func logIn(email: String, password: String) async throws -> String {
        try await auth.signIn(email: email, password: password)
    }

    /// Makes `email` the signed-in user's login email: sends the confirmation link and saves
    /// the number → email lookup. The profile's email is saved by the caller.
    func setLoginEmail(_ email: String) async throws {
        guard let uid = auth.currentUserId, let phone = auth.currentPhoneNumber else {
            throw AuthError.needsFreshCode
        }
        let normalised = EmailFormat.normalised(email)
        try await auth.requestLoginEmail(normalised)
        try await store.set(LoginEmailEntry(id: phone, userId: uid, email: normalised),
                            at: FirestorePath.loginEmail(phone))
    }

    func signOut() {
        do {
            try auth.signOut()
        } catch {
            lastError = error.localizedDescription
        }
        currentUser = nil
        state = .signedOut
    }

    private func loadProfile(uid: String) async {
        do {
            currentUser = try await store.get(AppUser.self, at: FirestorePath.user(uid))
            await markEmailVerifiedIfConfirmed()
        } catch {
            lastError = error.localizedDescription
            currentUser = nil
        }
        // Signed in but no profile yet = brand-new user (Register screen will handle it).
        state = .signedIn
    }

    /// Once the user has opened the email link, the profile shows the email as verified.
    private func markEmailVerifiedIfConfirmed() async {
        guard var user = currentUser, let email = user.email, !user.isEmailVerified,
              let verified = await auth.verifiedLoginEmail(),
              verified.lowercased() == email.lowercased() else { return }
        user.isEmailVerified = true
        try? await store.set(user, at: FirestorePath.user(user.id))
        currentUser = user
    }

    /// The signed-in user id, if any.
    var userId: String? { auth.currentUserId }

    /// Logged in (the code was right) but no profile yet: a brand-new user who still has
    /// to say their name. RootView shows the "Nice to meet you" step (task A2).
    var needsProfile: Bool { state == .signedIn && currentUser == nil && userId != nil }

    /// Admins see the separate administrator view (tasks X1–X3).
    var isAdmin: Bool { currentUser?.role == .admin }

    /// Restricted members can browse but not create (task X4).
    var isLimited: Bool { currentUser?.isLimited ?? false }
}
