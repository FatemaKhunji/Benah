// PaymentViewModel.swift
// Drives the payment screens (task P1), following the Figma flow "07 · Shared payments":
//
//   review ──Pay──► confirm dialog ──► processing ──► success
//     ▲                (card: Confirm,        │
//     │                 Apple Pay / BenefitPay└──► failed ──Try again──► processing (retry)
//     └──────────── Use another method ───────────────┘
//
// 📘 Learning note: why an enum for the step?
// The screen can only be in ONE step at a time. An enum makes that impossible to get
// wrong (you can't be "processing" and "failed" together), and the view just switches on it.

import Foundation
import Observation

@Observable
@MainActor
final class PaymentViewModel {
    enum Step: Equatable {
        case review
        case processing
        case failed(message: String)
        case succeeded(PaymentOutcome)
    }

    /// The pop-up shown after tapping Pay. Each method has its own (Figma: ConfirmPayment,
    /// ApplePayConfirm, OpeningBenefitPay).
    enum Dialog: Equatable {
        case confirmCard
        case applePay
        case benefitPay
    }

    let request: PaymentRequest
    var method: PaymentRecord.Method = .card
    private(set) var step: Step = .review
    var dialog: Dialog?
    /// 1 on the first try, 2 after "Try again", …
    private(set) var attempt = 0

    /// Testing switch (Debug builds only): the first attempt is declined, so you can see
    /// the "Payment didn't go through" screen. "Try again" then succeeds.
    var declineFirstAttempt = false

    private let session: AppSession

    init(request: PaymentRequest, session: AppSession) {
        self.request = request
        self.session = session
    }

    // MARK: Text for the buttons

    var payButtonTitle: String {
        switch method {
        case .card: "Pay \(request.amount.formatted())"
        case .applePay: "Pay with Apple Pay"
        case .benefitPay: "Pay with BenefitPay"
        }
    }

    var isProcessing: Bool { step == .processing }

    // MARK: Actions

    /// "Pay" in the bottom bar: open the dialog for the chosen method.
    func payTapped() {
        switch method {
        case .card: dialog = .confirmCard
        case .applePay: dialog = .applePay
        case .benefitPay: dialog = .benefitPay
        }
    }

    func cancelDialog() {
        dialog = nil
    }

    /// Apple Pay and BenefitPay have no Confirm button: in real life you double-click the side
    /// button or approve in the BenefitPay app. We pretend that happens after a short wait.
    /// Called from the dialog's `.task`, so closing the dialog cancels it.
    func waitForWalletApproval() async {
        guard dialog == .applePay || dialog == .benefitPay else { return }
        do {
            try await Task.sleep(for: .seconds(dialog == .applePay ? 1.5 : 2.5))
        } catch {
            return // cancelled: the person tapped Cancel
        }
        guard dialog != nil else { return }
        // A new Task: closing the dialog cancels THIS task, and the payment must keep going.
        Task { await confirm() }
    }

    /// "Confirm payment" (card) or the wallet approved.
    func confirm() async {
        dialog = nil
        await process()
    }

    /// "Try again" on the failed screen: same method, straight to processing.
    func retry() async {
        await process()
    }

    /// "Use another method": back to the review screen.
    func chooseAnotherMethod() {
        step = .review
    }

    private func process() async {
        guard let payer = session.currentUser else {
            step = .failed(message: "Please sign in again, then try once more.")
            return
        }
        attempt += 1
        step = .processing
        do {
            let outcome = try await session.payments.pay(request, method: method, payer: payer,
                                                         simulateDecline: declineFirstAttempt && attempt == 1)
            step = .succeeded(outcome)
        } catch {
            step = .failed(message: error.localizedDescription)
        }
    }

    // MARK: Success screen text

    /// "Your Round 1 contribution to Family Circle is recorded." For a Qattah, adds
    /// "2 of 3 people have now paid."
    func successMessage(for outcome: PaymentOutcome) -> String {
        guard let paid = outcome.paidCount, let people = outcome.peopleCount, people > 0,
              case .qattahShare = request.target else {
            return request.successMessage
        }
        return "\(request.successMessage) \(paid) of \(people) people have now paid."
    }
}
