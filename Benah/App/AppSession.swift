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
    /// The rules agreed to on this phone, in case the profile loses them.
    private let agreements: AgreementMemory

    private(set) var state: State = .loading
    private(set) var currentUser: AppUser?
    var lastError: String?
    /// Shown once on the Log in screen after the app signed someone out by itself
    /// (a deactivated admin account, task X3).
    var signOutNotice: String?

    init(store: DataStore,
         auth: AuthService,
         analytics: AnalyticsService = ConsoleAnalyticsService(),
         imageUploader: ImageUploadService = LocalImageUploadService(),
         agreements: AgreementMemory = AgreementMemory()) {
        self.store = store
        self.auth = auth
        self.analytics = analytics
        self.imageUploader = imageUploader
        self.agreements = agreements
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

    /// Creates or updates the signed-in user's profile document. `user` may be an older copy
    /// (another phone), so the rules agreed to since then are kept.
    func saveProfile(_ user: AppUser) async throws {
        let mine = agreements.filled(user), path = FirestorePath.user(user.id)
        let saved: AppUser
        do {
            saved = try await store.update(AppUser.self, at: path) { newest in
                newest = mine.keepingAgreements(of: newest)
            }
        } catch DataStoreError.notFound {
            try await store.set(mine, at: path) // a new account
            saved = mine
        }
        // Lets people who have this number in their contacts invite this user.
        let digits = PhoneContacts.normalise(user.phone)
        if digits.count == 8 {
            try? await store.set(PhoneIndexEntry(id: digits, userId: user.id), at: FirestorePath.phoneIndex(digits))
        }
        currentUser = saved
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
            JamiyaReminders.signedOut()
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

    /// The super admin deactivated this admin account: sign out and say why on Log in.
    func signOutDeactivatedAdmin() async {
        await signOut()
        signOutNotice = "This admin account is deactivated. Ask the super admin to reactivate it."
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
        currentUser = agreements.filled(fresh)
        restoreAgreements(missingFrom: fresh)
    }

    /// Follows an administrator restricting or restoring this account while the app is open, so
    /// the buttons grey out (or come back) straight away and not only after opening Benah again.
    /// Only those two fields are taken, so nothing this person is editing is replaced.
    func followRestriction() async {
        guard let uid = userId else { return }
        do {
            for try await saved in store.listen(AppUser.self, at: FirestorePath.user(uid)) {
                guard let saved, var user = currentUser, user.id == saved.id,
                      user.status != saved.status || user.restrictedUntil != saved.restrictedUntil else { continue }
                user.status = saved.status
                user.restrictedUntil = saved.restrictedUntil
                currentUser = user
            }
        } catch {} // signed out, or the account was deleted
    }

    /// Waits for a timed restriction to end, then tells the screens to look again. Nothing is
    /// saved at that moment (the end date just passes), so an open app would stay greyed out.
    func waitForRestrictionEnd() async {
        guard let user = currentUser, user.isLimited, let end = user.restrictedUntil else { return }
        while end > .now {
            do { try await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.5)) } catch { return }
        }
        // The profile itself stays as it is saved; only the screens that read it redraw.
        withMutation(keyPath: \.currentUser) {}
    }

    private func loadProfile(uid: String) async {
        do {
            let loaded = try await store.get(AppUser.self, at: FirestorePath.user(uid))
            currentUser = loaded.map(agreements.filled)
            if let loaded { restoreAgreements(missingFrom: loaded) }
            // A deactivated admin can't use Benah at all: signed straight out again.
            if currentUser?.role == .admin,
               let staff = await AdminService.staffRecord(for: uid, store: store), !staff.isActive {
                await signOutDeactivatedAdmin()
                return
            }
            SavedLogin.forgetUnless(phone: currentUser?.phone)
            await markEmailVerifiedIfConfirmed()
            await repairLoginEmailLookup()
        } catch {
            lastError = error.localizedDescription
            currentUser = nil
        }
        // Signed in but no profile yet = brand-new user (Register screen will handle it).
        state = .signedIn
        // On its own, so opening the app doesn't wait for it.
        Task { await noteModulesUsed() }
    }

    /// Someone who already has a Jam'iya, Lammah or Qattah isn't shown that module's rules,
    /// even if they started before agreements were saved. Remembered on the profile, so it
    /// still counts after they leave the group.
    private func noteModulesUsed() async {
        guard let user = currentUser, user.role == .member else { return }
        let unknown = Set(Module.allCases.filter { user.needsTerms(for: $0) })
        guard !unknown.isEmpty else { return }
        let used = await ModuleUse.used(by: user.id, among: unknown, store: store)
        guard !used.isEmpty, currentUser?.id == user.id else { return }
        currentUser?.markUsed(used)
        // Only this field, on the newest copy. If saving fails, it is worked out again next time.
        _ = try? await store.update(AppUser.self, at: FirestorePath.user(user.id)) { $0.markUsed(used) }
    }

    /// Once the user has opened the email link, the profile shows the email as verified.
    private func markEmailVerifiedIfConfirmed() async {
        guard let user = currentUser, let email = user.email, !user.isEmailVerified,
              let verified = await auth.verifiedLoginEmail(),
              verified.lowercased() == email.lowercased() else { return }
        // Only this field: another save at the same moment isn't undone.
        _ = try? await store.update(AppUser.self, at: FirestorePath.user(user.id)) { $0.isEmailVerified = true }
        currentUser?.isEmailVerified = true
    }
    
    /// Looks again whether the email link was opened, so Personal details can say "verified".
    /// Firebase ends the old session once the new email is confirmed, so if that happened the
    /// person is taken to Log in with a short explanation, instead of seeing a broken screen.
    func refreshEmailStatus() async {
        _ = await auth.verifiedLoginEmail()
        if state == .signedIn, auth.currentUserId == nil {
            await signOut()
            signOutNotice = "For your security, please log in again. If you just opened the email link, you can now log in with your new email too."
            return
        }
        await markEmailVerifiedIfConfirmed()
    }

    /// The signed-in user id, if any.
    var userId: String? { auth.currentUserId }

    /// Logged in (the code was right) but no profile yet: a brand-new user who still has
    /// to say their name. RootView shows the "Nice to meet you" step (task A2).
    var needsProfile: Bool { state == .signedIn && currentUser == nil && userId != nil }

    /// Show this module's rules before creating or joining: only the first time, never to
    /// someone who agreed to them or used the module before.
    func needsTerms(for module: Module) -> Bool { currentUser?.needsTerms(for: module) ?? true }

    /// Remembered at once here and on this phone, then saved on the profile (Firestore), so it
    /// survives a reinstall. If that fails, it's saved the next time the profile loads.
    func recordTermsAccepted(for module: Module) async {
        guard var user = currentUser, !user.hasAcceptedTerms(for: module) else { return }
        user.acceptTerms(for: module)
        currentUser = user
        agreements.remember(user)
        await saveAgreements(of: user)
    }

    /// The running save of `restoreAgreements`.
    @ObservationIgnored private(set) var restoringAgreements: Task<Void, Never>?

    /// Agreed to on this phone, but not on the saved profile: an older version of the app saves
    /// the profile without the dates it doesn't know, or saving failed.
    private func restoreAgreements(missingFrom saved: AppUser) {
        agreements.remember(saved)
        let mine = agreements.filled(saved)
        guard mine != saved else { return }
        restoringAgreements = Task { await saveAgreements(of: mine) }
    }

    /// Only the missing dates, on the newest copy: another save at the same moment isn't undone.
    private func saveAgreements(of user: AppUser) async {
        _ = try? await store.update(AppUser.self, at: FirestorePath.user(user.id)) { $0 = $0.keepingAgreements(of: user) }
    }

    /// Admins see the separate administrator view (tasks X1–X3).
    var isAdmin: Bool { currentUser?.role == .admin }

    /// Restricted members can browse but not create (task X4).
    var isLimited: Bool { currentUser?.isLimited ?? false }
}
