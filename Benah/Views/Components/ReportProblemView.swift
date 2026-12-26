// ReportProblemView.swift
// Task G2 (Ghufran Shehab): "Report a problem" from the group menu.
// Saves a Report to the reports collection; admins see it in X2.

import SwiftUI

struct ReportProblemView: View {
    let groupId: String
    let groupName: String
    let module: Module?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var reason = ""
    @State private var details: String
    @State private var isSending = false

    /// `details`: what "Tell us more" starts with (which payment it's about). It can be changed.
    init(groupId: String, groupName: String, module: Module? = nil, details: String = "") {
        self.groupId = groupId
        self.groupName = groupName
        self.module = module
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
                    Text("An administrator will look at this. \(groupName) won't see who reported it.")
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

    /// Saves the report to Firestore: reports/{new id}.
    private func send() async {
        guard let user = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        let report = Report(id: session.store.newId(),
                            reporterId: user.id,
                            reporterName: user.fullName,
                            module: module,
                            groupId: groupId,
                            groupName: groupName,
                            reason: reason,
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            toasts.show("Thanks. Your report was sent.")
            dismiss()
        } catch {
            toasts.show("Couldn't send. Try again.", tone: .danger)
        }
    }
}
