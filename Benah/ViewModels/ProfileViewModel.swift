// ProfileViewModel.swift
// Data for the Profile tab (Figma: Profile, Profile-NewAccount) and its two
// settings screens: Personal details (EditProfile) and Preferences (LanguageNotifications).

import Foundation
import Observation
import UserNotifications

// MARK: - Profile

@Observable
@MainActor
final class ProfileViewModel {
    /// Groups you created (Jam'iya + Lammah + Qattah).
    private(set) var hostingCount = 0
    /// Groups you're in that someone else created.
    private(set) var participatingCount = 0
    private(set) var savedGroupCount = 0
    private(set) var isLoading = true

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    /// "2 groups", or "None yet" for a new account (Figma: Profile-NewAccount).
    /// The phone's contacts are the list of people (team decision), so only groups are counted.
    var groupsSummary: String {
        savedGroupCount == 0 ? "None yet" : "\(savedGroupCount) \(savedGroupCount == 1 ? "list" : "lists")"
    }

    func load() async {
        guard let uid = session.userId else { return }
        let store = session.store

        // `try?` = if one list fails (e.g. offline), count it as empty instead of failing the screen.
        let jamiyas = (try? await store.list(Jamiya.self, in: FirestorePath.jamiyas,
                                             whereArray: "memberIds", contains: uid)) ?? []
        let lammahs = (try? await store.list(Lammah.self, in: FirestorePath.lammahs,
                                             whereArray: "participantIds", contains: uid)) ?? []
        let qattahs = ((try? await store.list(Qattah.self, in: FirestorePath.qattahs,
                                             whereArray: "participantIds", contains: uid)) ?? [])
            .filter { !$0.hasLeft(uid) }
        let hostIds = jamiyas.map(\.hostId) + lammahs.map(\.hostId) + qattahs.map(\.hostId)
        hostingCount = hostIds.filter { $0 == uid }.count
        participatingCount = hostIds.count - hostingCount

        await loadGroupCount()
        isLoading = false
    }

    /// Only the "Your groups" count, when coming back from Your groups.
    func loadGroupCount() async {
        guard let uid = session.userId else { return }
        savedGroupCount = ((try? await session.store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: uid))) ?? []).count
    }
}

// MARK: - Personal details

@Observable
@MainActor
final class PersonalDetailsViewModel {
    var firstName: String {
        didSet {
            let clean = Self.lettersOnly(firstName)
            if clean != firstName {
                firstName = clean
                firstNameRejected = true
            } else if firstName != oldValue {
                firstNameRejected = false
            }
        }
    }
    var surname: String {
        didSet {
            let clean = Self.lettersOnly(surname)
            if clean != surname {
                surname = clean
                surnameRejected = true
            } else if surname != oldValue {
                surnameRejected = false
            }
        }
    }
    /// true right after a digit or symbol was blocked (shows "Letters only").
    var firstNameRejected = false
    var surnameRejected = false
    var email: String
    private(set) var isSaving = false
    private(set) var errorMessage: String?
    /// Turns on after the first Save tap, so errors don't show while typing the first time.
    private(set) var showErrors = false
    
    /// The email change needs a recent sign-in: the screen then asks for the password.
    var askForPassword = false
    
    /// Shown inside the password pop-up after a wrong try.
    var passwordError: String?
    private var passwordTries = 0
    
    private let lockKey = "passwordLockUntil"
    private let lockSeconds: TimeInterval = 60

    /// A message while the password pop-up is paused, or nil when it can be used.
    private func pausedMessage() -> String? {
        guard let until = UserDefaults.standard.object(forKey: lockKey) as? Date, until > .now else { return nil }
        let minutes = Int((until.timeIntervalSinceNow / 60).rounded(.up))
        return "Too many wrong passwords. Try again in \(minutes) \(minutes == 1 ? "minute" : "minutes")."
    }

    let phone: String
    private let original: AppUser
    private let session: AppSession

    init(session: AppSession) {
        self.session = session
        let user = session.currentUser ?? AppUser(id: "", firstName: "", surname: "", phone: "")
        original = user
        firstName = user.firstName
        surname = user.surname
        email = user.email ?? ""
        phone = user.phone
    }

    var firstNameError: String? {
        showErrors && trimmed(firstName).isEmpty ? "Enter your first name" : nil
    }

    var surnameError: String? {
        showErrors && trimmed(surname).isEmpty ? "Enter your surname" : nil
    }

    var emailError: String? {
        guard showErrors else { return nil }
        let value = trimmed(email)
        if value.isEmpty {
            // The email logs in once added, so it can be changed but not removed.
            return original.email == nil ? nil : "Your email is used to log in. You can change it, but not remove it."
        }
        return EmailFormat.isValid(value) ? nil : "Enter an email like name@example.com"
    }

    /// Under the email field.
    var emailHelper: String? {
        if emailChanged && !trimmed(email).isEmpty {
            return "We'll send a link. After you open it, you'll be asked to log in again, then you can log in with this email."
        }
        if original.email != nil && !emailChanged {
            let verified = session.currentUser?.isEmailVerified ?? original.isEmailVerified
            return verified ? "You can log in with this email" : "Open the link we sent, then log in again to start using this email."
        }
        return "Add it to log in with your email too"
    }

    var emailChanged: Bool { trimmed(email).lowercased() != (original.email ?? "").lowercased() }

    var hasChanges: Bool {
        trimmed(firstName) != original.firstName || trimmed(surname) != original.surname || emailChanged
    }

    /// Phone shown as "+973 3XXX XXXX".
    var formattedPhone: String {
        phone.count == 8 ? "+973 \(phone.prefix(4)) \(phone.suffix(4))" : "+973 \(phone)"
    }

    /// Returns true when saved (the screen then closes).
    func save() async -> Bool {
        showErrors = true
        guard firstNameError == nil, surnameError == nil, emailError == nil else { return false }
        guard hasChanges else { return true }

        var user = original
        user.firstName = trimmed(firstName)
        user.surname = trimmed(surname)
        let newEmail = trimmed(email)
        if emailChanged {
            user.email = EmailFormat.normalised(newEmail)
            // A new email must be confirmed again: the link Benah sends (Figma: VerifyNewEmail).
            user.isEmailVerified = false
        }

        isSaving = true
        defer { isSaving = false }
        do {
            if emailChanged {
                try await session.setLoginEmail(newEmail)
            }
            try await session.saveProfile(user)
            return true
        } catch AuthError.needsFreshCode {
            if let paused = pausedMessage() {
                errorMessage = paused
                return false
            }
            errorMessage = nil
            passwordError = nil
            passwordTries = 0
            askForPassword = true
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
    
    /// Signs in again with the password the person typed (a fresh sign-in), then saves as before.
    /// 5 wrong tries pause the pop-up for a minute. The person stays signed in.
    func confirmPassword(_ password: String) async -> Bool {
        do {
            _ = try await session.logIn(phone: original.phone, password: password)
        } catch {
            switch error {
            case AuthError.wrongPassword, AuthError.wrongEmailPassword:
                passwordTries += 1
                if passwordTries >= 5 {
                    UserDefaults.standard.set(Date.now.addingTimeInterval(lockSeconds), forKey: lockKey)
                    askForPassword = false
                    errorMessage = pausedMessage()
                } else {
                    let left = 5 - passwordTries
                    passwordError = "That password isn't right. \(left) \(left == 1 ? "try" : "tries") left."
                }
            default:
                passwordError = error.localizedDescription
            }
            return false
        }
        passwordError = nil
        askForPassword = false
        UserDefaults.standard.removeObject(forKey: lockKey)
        return await save()
    }
    
    /// Names can only hold letters (English or Arabic) and spaces.
    private static func lettersOnly(_ text: String) -> String {
        text.filter { $0.isLetter || $0 == " " }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Preferences

@Observable
@MainActor
final class PreferencesViewModel {
    private(set) var errorMessage: String?
    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    var language: AppUser.Language { session.currentUser?.language ?? .english }
    
    var allNotificationsOn: Bool { session.currentUser?.allNotificationsOn ?? true }

    /// What the iPhone itself says about notifications for Benah (Settings → Notifications).
    enum Permission { case unknown, notAsked, denied, allowed }
    private(set) var permission: Permission = .unknown

    func refreshPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .notDetermined: permission = .notAsked
        case .denied: permission = .denied
        default: permission = .allowed
        }
    }

    /// The iPhone's own "Allow notifications?" question (only asked once; after "Don't Allow"
    /// the person has to turn it on in Settings).
    func allowNotifications() async {
        let allowed = await NotificationPermission.requestIfNeeded()
        if allowed, let uid = session.userId { await DeviceRegistry.register(userId: uid, store: session.store) }
        await refreshPermission()
    }

    /// All on, or all off. Each topic can still be switched on or off by itself afterwards.
    func setAllNotifications(_ on: Bool) async {
        await update { $0.setOffTopics(on ? [] : Set(NotificationTopic.allCases.map(\.rawValue))) }
    }

    func isOn(_ topic: NotificationTopic) -> Bool {
        session.currentUser?.wantsNotifications(about: topic) ?? true
    }

    func setLanguage(_ language: AppUser.Language) async {
        await update { $0.language = language }
    }

    func set(_ topic: NotificationTopic, on: Bool) async {
        await update { user in
            var off = user.offTopics
            if on { off.remove(topic.rawValue) } else { off.insert(topic.rawValue) }
            user.setOffTopics(off)
        }
    }

    /// Changes the profile and saves it straight away (settings have no Save button, like iOS Settings).
    private func update(_ change: (inout AppUser) -> Void) async {
        guard var user = session.currentUser else { return }
        change(&user)
        do {
            try await session.saveProfile(user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension AppUser {
    /// "English · Light · 5 alerts on" (the Preferences row on the Profile tab).
    func preferencesSummary(appearance: AppAppearance) -> String {
        let alertsOn = NotificationTopic.allCases.filter { wantsNotifications(about: $0) }.count
        let languageName = language == .arabic ? "العربية" : "English"
        return "\(languageName) · \(appearance.title) · \(alertsOn) alerts on"
    }
}
