// ReportProblemView.swift
// Task G2 (Ghufran Shehab): "Report a problem" from the group menu.
// Saves a Report to the reports collection; admins see it in X2.

import SwiftUI

struct ReportProblemView: View {
    let groupId: String
    let groupName: String
    let module: Module?
    /// Opened from this payment's details. The admin who takes the report can then see it.
    let payment: JamiyaPayment?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var reason: String
    @State private var details: String
    @State private var isSending = false

    /// `reason` and `details` ("Tell us more") are only what the form starts with. Both can be changed.
    init(groupId: String, groupName: String, module: Module? = nil, payment: JamiyaPayment? = nil,
         reason: String = "", details: String = "") {
        self.groupId = groupId
        self.groupName = groupName
        self.module = module
        self.payment = payment
        _reason = State(initialValue: reason)
        _details = State(initialValue: details)
    }

    /// The money reasons only where money moves (Jam'iya, Qattah), see ReportReason.
    private var reasons: [String] { ReportReason.choices(for: module) }

    var body: some View {
        NavigationStack {
            Form {
                Section("What's wrong?") {
                    Picker("Reason", selection: $reason) {
                        Text("Choose a reason").tag("")
                        ForEach(reasons, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                }
                Section {
                    TextField("Tell us more (optional)", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                } footer: {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text("An administrator will look at this. \(groupName) won't see who reported it.")
                        if let payment {
                            Text("Benah's team will see this payment\(payment.hasProof ? " and its screenshot" : "").")
                        }
                    }
                }
            }
            .navigationTitle("Report a problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? "Sending…" : "Send") {
                        Task { await send() }
                    }
                    .disabled(reason.isEmpty || isSending)
                }
            }
        }
    }

    /// Saves the report to Firestore: reports/{new id}, or the payment's own report id.
    private func send() async {
        guard let user = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        let newId = session.store.newId()
        var report = Report(id: payment.map { Report.id(forPayment: $0.id, by: user.id) } ?? newId,
                            reporterId: user.id,
                            reporterName: user.fullName,
                            module: module,
                            groupId: groupId,
                            groupName: groupName,
                            paymentId: payment?.id,
                            reason: reason,
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            do {
                try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            } catch let error as NSError where payment != nil && error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                // I already reported this payment, and a sent report can't be changed: send a new one.
                report.id = newId
                try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            }
            toasts.show("Thanks. Your report was sent.")
            dismiss()
        } catch {
            toasts.show("Couldn't send. Try again.", tone: .danger)
        }
    }
}
