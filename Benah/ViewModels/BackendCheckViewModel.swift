// BackendCheckViewModel.swift
// Logic for the developer "Backend check" screen: signs in with a test number,
// writes your profile to Firestore and reads it back.

import Foundation
import Observation

@Observable
@MainActor
final class BackendCheckViewModel {
    struct LogLine: Identifiable {
        let id = UUID()
        let ok: Bool
        let text: String
    }

    var phone = "39123456"
    var code = SampleData.otpCode
    private(set) var log: [LogLine] = []
    private(set) var isRunning = false

    private let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    var backend: Backend { session.backend }

    func runCheck() async {
        isRunning = true
        log = []
        defer { isRunning = false }

        add(true, "Backend in use: \(session.backend.rawValue)")
        add(true, CloudinaryConfig.load() == nil
            ? "Cloudinary not set up (photos stay on the phone)"
            : "Cloudinary configured")
        do {
            let verificationId = try await session.auth.sendCode(toLocalNumber: phone)
            add(true, "Code requested for +973 \(phone)")

            // Sample data makes a new random code each time; Firebase test numbers use 482915.
            let codeToUse = (session.auth as? SampleAuthService)?.lastSentCode ?? code
            let uid = try await session.auth.verify(code: codeToUse, verificationId: verificationId)
            add(true, "Signed in. User id: \(uid)")

            var profile = try await session.store.get(AppUser.self, at: FirestorePath.user(uid))
                ?? AppUser(id: uid, firstName: "Fatima", surname: "Ahmed", phone: phone)
            profile.notificationsEnabled = true
            try await session.store.set(profile, at: FirestorePath.user(uid))
            add(true, "Wrote users/\(uid)")

            let readBack = try await session.store.get(AppUser.self, at: FirestorePath.user(uid))
            add(readBack != nil, readBack.map { "Read back: \($0.fullName)" } ?? "Could not read the profile back")

            try await session.notifications.send(to: [uid], kind: .general, module: nil,
                                                 title: "Backend check passed",
                                                 body: "Notifications are working.")
            add(true, "Sent yourself a test notification")

            session.analytics.log(.login, ["method": "phone_test"])
            add(true, "Logged an Analytics event")

            await session.didSignIn(uid: uid)
            add(true, "All good. The backend works ✅")
        } catch {
            add(false, "Failed: \(error.localizedDescription)")
        }
    }

    private func add(_ ok: Bool, _ text: String) {
        log.append(LogLine(ok: ok, text: text))
    }
}
