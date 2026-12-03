// NewUserDemo.swift
// Developer helper for tasks H1/H2 (Fatima Alrafaei), SAMPLE DATA ONLY.
//
// Until the sign-up screens (A2) are merged, sample mode always signs you in as
// Fatima Ahmed, who already has groups. These two functions let you see what a
// brand-new account looks like, and switch back, from Profile → Developer.
//
// The new account has nothing yet except one invitation: someone added their
// mobile number to a Jam'iya before they installed the app.

import Foundation

extension AppSession {
    /// Signs in as a new sample user with an empty account.
    func tryAsNewUser() async {
        guard backend == .sample else { return }
        do {
            let phone = "39990001"
            let verificationId = try await auth.sendCode(toLocalNumber: phone)
            let uid = try await auth.verify(code: SampleData.otpCode, verificationId: verificationId)

            let invitation = AppNotification(
                id: "new_invite", kind: .invitation, module: .jamiya,
                title: "Hasan Jaffar invited you to Office Circle",
                body: "Jam'iya · BHD 40.000 a month",
                groupId: SampleData.officeCircle.id)
            try await store.set(invitation, at: "\(FirestorePath.notifications(of: uid))/\(invitation.id)")

            try await saveProfile(AppUser(id: uid, firstName: "Fatima", surname: "Alrafaei", phone: phone))
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Back to the sample account with groups (Fatima Ahmed).
    func switchToSampleUser() async {
        guard backend == .sample else { return }
        do {
            let verificationId = try await auth.sendCode(toLocalNumber: SampleData.fatima.phone)
            let uid = try await auth.verify(code: SampleData.otpCode, verificationId: verificationId)
            await didSignIn(uid: uid)
        } catch {
            lastError = error.localizedDescription
        }
    }
}
