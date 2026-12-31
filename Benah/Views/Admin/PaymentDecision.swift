// PaymentDecision.swift
// The admin's answer about a reported payment, the same in Jam'iya and Qattah (31 Dec, Sarah):
// a question with two choices, "Received" and "Didn't receive". It's only a choice: the admin then
// picks what should happen below, and Resolve report saves both. No pop-up here.
// (ReportedPaymentSection and ReportedQattahPaymentSection decide when it's shown.)

import SwiftUI

struct PaymentDecisionChoice: View {
    /// "Did Sarah receive it?"
    let question: String
    /// What to look at before choosing.
    let hint: String
    var canReceive = true
    var canRefuse = true
    /// The payment counts as paid now, so the red choice takes that back.
    var undoesPaid = false
    /// What happens after "Didn't receive", in one short line.
    let refuseMessage: String
    /// Received, not received, or nothing chosen yet.
    let picked: Bool?
    let isWorking: Bool
    /// Tapping the chosen one again takes the choice back (nil).
    let pick: (Bool?) -> Void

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
            // Green and red, like lifting or keeping a restriction.
            if canReceive {
                choice(true, "Received", color: Color.benah.success, tint: Color.benah.successTint)
            }
            if canRefuse {
                choice(false, undoesPaid ? "Change to not paid" : "Didn't receive", color: Color.benah.danger, tint: Color.benah.dangerTint)
            }
            if let picked {
                Text("\(picked ? "It will count as paid." : refuseMessage) Saved when you tap Resolve report.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Space.s8)
        .disabled(isWorking)
    }

    /// The same look as the actions under "What should happen?".
    private func choice(_ received: Bool, _ title: String, color: Color, tint: Color) -> some View {
        let isOn = picked == received
        return Button { pick(isOn ? nil : received) } label: {
            HStack(spacing: Space.s12) {
                RadioMark(isOn: isOn, color: color)
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(color)
                Spacer(minLength: 0)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(isOn ? tint : Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn ? color : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
