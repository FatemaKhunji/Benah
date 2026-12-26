// AskQuestionView.swift
// Profile → Q&A → Ask a question: the user writes a question and sends it to Benah Team.
// It is saved as a Report with no group (isQuestion is true), so the administrators
// see it in their Reports list and can reply.
//
// 📘 Learning note: reusing a model
// A question has the same parts as a report (who sent it, the text, a status, a date),
// so we reuse Report instead of making a new collection. `isQuestion` tells them apart.

import SwiftUI

struct AskQuestionView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var question = ""
    @State private var isSending = false

    private let maxLength = 500

    private var trimmed: String {
        question.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Type your question", text: $question, axis: .vertical)
                        .lineLimit(4...8)
                        .onChange(of: question) { _, new in
                            if new.count > maxLength { question = String(new.prefix(maxLength)) }
                        }
                } footer: {
                    Text("Can't find something, or not sure how to use it? Tell us. Benah team reads every question.")
                }
            }
            .navigationTitle("Ask a question")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? "Sending…" : "Send") {
                        Task { await send() }
                    }
                    .disabled(trimmed.isEmpty || isSending)
                }
            }
        }
    }

    /// Saves the question to Firestore: reports/{new id}, with no group.
    private func send() async {
        guard let user = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        let report = Report(id: session.store.newId(),
                            reporterId: user.id,
                            reporterName: user.fullName,
                            module: nil,
                            groupId: nil,
                            groupName: nil,
                            reason: String(trimmed.prefix(100)),
                            details: trimmed,
                            isQuestion: true)
        do {
            try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            toasts.show("Thanks. Your question was sent.")
            dismiss()
        } catch {
            toasts.show("Couldn't send. Try again.", tone: .danger)
        }
    }
}
