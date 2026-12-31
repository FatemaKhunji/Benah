// PaymentDecision.swift
// The admin's answer about a reported payment, the same in Jam'iya and Qattah (31 Dec, Sarah):
// a question with two clear buttons, "Received" and "Didn't receive". The answer closes the report,
// unless the admin also wants to warn someone.
// (ReportedPaymentSection and ReportedQattahPaymentSection decide when it's shown.)

import SwiftUI

struct PaymentDecisionButtons: View {
    /// "Did Sarah receive it?"
    let question: String
    /// What to look at before choosing.
    let hint: String
    var canReceive = true
    var canRefuse = true
    /// The payment counts as paid now, so the red button takes that back.
    var undoesPaid = false
    /// What happens to the payer after "Didn't receive".
    let refuseMessage: String
    let isWorking: Bool
    /// Why the last try wasn't saved.
    let problem: String?
    /// Received or not, and whether a warning comes next (then the report stays open for it).
    let decide: (_ received: Bool, _ warns: Bool) -> Void

    @State private var asksReceived = false
    @State private var asksRefused = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(question)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(hint)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.dangerTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if isWorking {
                // The buttons go away while it saves, so it can't be pressed twice.
                ProgressView("Saving your decision…").frame(maxWidth: .infinity, minHeight: 52)
            } else {
                // Green and red, like lifting or keeping a restriction.
                if canReceive {
                    Button { asksReceived = true } label: { Label("Received", systemImage: "checkmark.circle") }
                        .buttonStyle(AdminColorButtonStyle(color: Color.benah.textOnBrand, tint: Color.benah.success))
                }
                if canRefuse {
                    Button { asksRefused = true } label: {
                        Label(undoesPaid ? "Change to not paid" : "Didn't receive", systemImage: "xmark.circle")
                    }
                    .buttonStyle(AdminColorButtonStyle(color: Color.benah.danger, tint: Color.benah.dangerTint))
                }
            }
        }
        .padding(.vertical, Space.s8)
        .alert("Mark it as received?", isPresented: $asksReceived) {
            Button("Received") { decide(true, false) }
            Button("Received, and send a warning") { decide(true, true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The payment will count as paid. Both of them are told, and this report closes unless you send a warning too. You can't undo this.")
        }
        .background {
            // On its own view: one view shows only one alert.
            Color.clear.alert(undoesPaid ? "Change to not paid?" : "Mark it as not received?", isPresented: $asksRefused) {
                Button(undoesPaid ? "Not paid" : "Didn't receive", role: .destructive) { decide(false, false) }
                if !undoesPaid {
                    Button("Didn't receive, and send a warning", role: .destructive) { decide(false, true) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(refuseMessage) Both of them are told, and this report closes\(undoesPaid ? "" : " unless you send a warning too"). You can't undo this.")
            }
        }
    }

    /// Says what went wrong, so a refused save never looks like nothing happened.
    static func problemText(_ error: Error) -> String {
        if let error = error as? AdminError, let text = error.errorDescription { return text }
        if (error as NSError).isPermissionDenied {
            return "Not saved: the database refused it. The newest Firebase rules may not be published yet."
        }
        return "Not saved. Check your connection and try again."
    }
}

/// What Benah's team decided, once it's saved.
struct PaymentDecisionResult: View {
    let received: Bool
    /// The report still waits for its own answer below.
    let isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(received ? "Decided: received" : "Decided: not received",
                  systemImage: received ? "checkmark.circle.fill" : "xmark.circle.fill")
                .benahFont(.bodyMStrong)
                .foregroundStyle(received ? Color.benah.success : Color.benah.danger)
            Text("\(received ? "It counts as paid." : "It doesn't count as paid.") Both of them were told.\(isOpen ? " Now finish the report below." : "")")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textPrimary)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(received ? Color.benah.successTint : Color.benah.dangerTint,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
