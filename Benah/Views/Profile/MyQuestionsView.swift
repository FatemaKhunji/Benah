// MyQuestionsView.swift
// Q&A → Your questions: shows the questions the user sent with "Ask a question"
// and Benah Team's reply (or "Waiting for a reply"). Questions are saved as reports
// (isQuestion == true); an administrator answers them in the admin Reports screen.
//
// 📘 Learning note: loading from Firestore
// `store.list(…, whereField: "reporterId", equals: id)` reads only the documents
// where reporterId is you. The security rules allow exactly that.

import SwiftUI

struct MyQuestionsView: View {
    @Environment(AppSession.self) private var session
    @State private var questions: [Report] = []
    @State private var isLoading = true
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s12) {
                if isLoading && questions.isEmpty {
                    ForEach(0..<3, id: \.self) { _ in
                        SkeletonBlock(height: 96, cornerRadius: Radius.lg)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading")
                } else if failed {
                    note("Couldn't load your questions. Pull down to try again.")
                } else if questions.isEmpty {
                    note("You haven't asked anything yet. Use Ask a question in Q&A.")
                } else {
                    ForEach(questions) { question in
                        card(question)
                    }
                }
            }
            .padding(Space.s20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Your questions")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Your questions")
        .refreshable { await load() }
        .task { await load() }
    }

    // MARK: Pieces

    private func note(_ text: String) -> some View {
        Text(text)
            .benahFont(.bodyM)
            .foregroundStyle(Color.benah.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.top, Space.s24)
    }

    private func card(_ question: Report) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(question.details.isEmpty ? question.reason : question.details)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
            Text(question.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textTertiary)
            Divider()
            if let reply = question.reply {
                Text("Benah Team replied")
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                Text(reply)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary)
                if let date = question.repliedAt {
                    Text(date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textTertiary)
                }
            } else {
                Label("Waiting for a reply", systemImage: "clock")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s16)
        .background(Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    // MARK: Loading

    private func load() async {
        guard let id = session.currentUser?.id else { return }
        do {
            let all = try await session.store.list(Report.self, in: FirestorePath.reports,
                                                   whereField: "reporterId", equals: id)
            questions = all.filter { $0.isQuestion == true }
                .sorted { $0.createdAt > $1.createdAt }
            failed = false
        } catch {
            failed = true
        }
        isLoading = false
    }
}
