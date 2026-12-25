// AppSession.swift
// The shared state of the whole app: who is signed in, and their profile.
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

    let store: DataStore
    let auth: AuthService
    let analytics: AnalyticsService
    let imageUploader: ImageUploadService
    /// The shared API for in-app notifications (see Services/NotificationService.swift).
    let notifications: NotificationService

    private(set) var state: State = .loading
    private(set) var currentUser: AppUser?
    var lastError: String?

    init(store: DataStore,
         auth: AuthService,
         analytics: AnalyticsService = ConsoleAnalyticsService(),
         imageUploader: ImageUploadService = LocalImageUploadService()) {
        self.store = store
        self.auth = auth
        self.analytics = analytics
        self.imageUploader = imageUploader
        self.notifications = NotificationService(store: store)
    }

    /// Builds the session the app uses: Firebase for sign-in and data.
    static func make() -> AppSession {
        AppSession(store: FirestoreDataStore(),
                   auth: FirebaseAuthService(),
                   analytics: FirebaseAnalyticsService(),
                   imageUploader: makeImageUploader())
    }

    /// Real Cloudinary uploads once Cloudinary.plist is added; until then photos stay on the phone.
    private static func makeImageUploader() -> ImageUploadService {
        if CloudinaryConfig.load() != nil {
            return CloudinaryUploadService()
        }
        return LocalImageUploadService()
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
        // A changed email only becomes the login once its link is opened, so the one before
        // it (previousEmail) is tried too.
        if let entry = try? await store.get(LoginEmailEntry.self, at: FirestorePath.loginEmail(digits)) {
            for email in [entry.email, entry.previousEmail].compactMap({ $0 }) {
                if let uid = try? await auth.signIn(email: email, password: password) { return uid }
            }
        }
        return try await auth.signIn(phone: digits, password: password)
    }

    func logIn(email: String, password: String) async throws -> String {
        try await auth.signIn(email: email, password: password)
    }

    /// "Forgot your password?" with email: Firebase emails a reset link (task X1, Sarah).
    func sendPasswordReset(email: String) async throws {
        try await auth.sendPasswordReset(toEmail: email)
    }

    /// Makes `email` the signed-in user's login email: sends the confirmation link and saves
    /// the number → email lookup. The profile's email is saved by the caller.
    func setLoginEmail(_ email: String) async throws {
        guard let uid = auth.currentUserId, let phone = auth.currentPhoneNumber else {
            throw AuthError.needsFreshCode
        }
        let normalised = EmailFormat.normalised(email)
        // The email the account logs in with right now, kept until the new link is opened.
        let current = await auth.verifiedLoginEmail()
        try await auth.requestLoginEmail(normalised)
        try await store.set(LoginEmailEntry(id: phone, userId: uid, email: normalised,
                                            previousEmail: current == normalised ? nil : current),
                            at: FirestorePath.loginEmail(phone))
    }

    /// Repairs the number → email lookup after any sign-in: if the email the account really
    /// logs in with isn't in it (an email changed before this fix), it's added, so
    /// "number + password" works again.
    private func repairLoginEmailLookup() async {
        guard let uid = auth.currentUserId, let phone = auth.currentPhoneNumber,
              let verified = await auth.verifiedLoginEmail() else { return }
        let path = FirestorePath.loginEmail(phone)
        let entry = try? await store.get(LoginEmailEntry.self, at: path)
        if let entry, entry.email == verified || entry.previousEmail == verified { return }
        let repaired = entry.map { LoginEmailEntry(id: phone, userId: uid, email: $0.email, previousEmail: verified) }
            ?? LoginEmailEntry(id: phone, userId: uid, email: verified)
        try? await store.set(repaired, at: path)
    }

    /// Set by Sign out from the app: the account screens open straight on Log in,
    /// without the "Ahlan!" welcome again. Not set for a new user who hasn't finished
    /// sign-up (they go back to the welcome screen).
    var opensLogInAfterSignOut = false

    /// True right after creating an account (not after logging in): the one time the
    /// Contacts + Notifications explainer (PermissionsView) is shown.
    var isNewSignUp = false

    func signOut() async {
        opensLogInAfterSignOut = currentUser != nil
        // This device stops getting this account's notifications: forget it first,
        // while still signed in (the rules only let the owner delete it).
        if let uid = userId {
            LocalNotifier.shared.stop()
            await DeviceRegistry.unregister(userId: uid, store: store)
        }
        do {
            try auth.signOut()
        } catch {
            lastError = error.localizedDescription
        }
        currentUser = nil
        isNewSignUp = false
        markSeenIntro()
        state = .signedOut
    }

    /// Someone signing out has used Benah before, so they get Welcome, not the
    /// first-time puzzle. Needed because deleting the app empties its settings
    /// ("hasJoinedPieces") while iPhone keeps the login in the Keychain: after a
    /// reinstall you open straight to Home, and Sign out would show the puzzle.
    /// A value that is already saved is kept, so the Debug button "Show onboarding
    /// again" (which saves false) still works.
    private func markSeenIntro(defaults: UserDefaults = .standard) {
        if defaults.object(forKey: "hasJoinedPieces") == nil {
            defaults.set(true, forKey: "hasJoinedPieces")
        }
    }

    /// Reads the profile again, e.g. after an administrator restricted or restored the
    /// account (the profile is otherwise read once, at sign-in). Keeps the old copy on error.
    func refreshProfile() async {
        guard let uid = userId,
              let fresh = try? await store.get(AppUser.self, at: FirestorePath.user(uid)) else { return }
        currentUser = fresh
    }

    /// Keeps `currentUser` in step with users/{uid} while signed in, so an administrator's
    /// Deactivate / Reactivate (task X3) shows at once, without signing out. Runs until the
    /// task is cancelled (RootView restarts it when the signed-in account changes).
    func watchProfile(uid: String) async {
        do {
            for try await fresh in store.listen(AppUser.self, at: FirestorePath.user(uid)) {
                guard let fresh, fresh.id == userId else { continue }
                if fresh != currentUser { currentUser = fresh }
            }
        } catch {
            // Signed out or offline: keep the copy we have. The next sign-in starts it again.
        }
    }

    private func loadProfile(uid: String) async {
        do {
            currentUser = try await store.get(AppUser.self, at: FirestorePath.user(uid))
            SavedLogin.forgetUnless(phone: currentUser?.phone)
            await markEmailVerifiedIfConfirmed()
            await repairLoginEmailLookup()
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

    /// Agreed to the Jam'iya terms already (creating or joining), so the terms sheet is skipped.
    var hasAcceptedTerms: Bool { currentUser?.termsAcceptedAt != nil }

    /// Saves the terms agreement on the profile (Firestore), so it survives a reinstall.
    func recordTermsAccepted() async {
        guard var user = currentUser, user.termsAcceptedAt == nil else { return }
        user.termsAcceptedAt = .now
        try? await saveProfile(user)
    }

    /// Admins see the separate administrator view (tasks X1–X3).
    var isAdmin: Bool { currentUser?.role == .admin }

    /// Restricted members can browse but not create (task X4).
    var isLimited: Bool { currentUser?.isLimited ?? false }

    /// Deactivated by an administrator (task X3): RootView shows AccountDeactivatedView only.
    var isDeactivated: Bool { currentUser?.isDeactivated ?? false }
}
