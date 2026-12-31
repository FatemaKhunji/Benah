// HowBenahWorksView.swift
// Profile → Q&A: short questions and answers. Tap a question to open its answer;
// opening another one closes the first. Below them: Ask a question and Your questions.
//
// 📘 Learning note: one open at a time
// `openIndex` remembers which question is open. Each row gets a Binding that is true
// only when its own number matches, so opening one closes the others by itself.

import SwiftUI

struct HowBenahWorksView: View {
    private let questions: [(question: String, answer: String)] = [
        ("How do I join a group?",
         "Ask the group's host for the join code. In the Jam'iya or Lammah tab, tap +, choose Join with a code and type it. You'll see a preview of the group first. For a Jam'iya you also agree to the terms, and then you're in. The host doesn't need to approve."),
        ("How do I pay my share?",
         "Pay outside Benah first, by BenefitPay, bank transfer or cash. Then open your Jam'iya, tap Record payment and choose how you paid. The person you paid confirms it, and gets reminders. If they don't confirm it, or say it didn't arrive, open the payment and tap Report a problem. Benah's team checks your screenshot and decides. Marked someone as paid by mistake? Report that payment too. In a Qattah, swipe left on the person and choose Paid by mistake."),
        ("Where can I see what I have paid?",
         "Open Profile, then Payment history. Pick a month to see what you paid in it. The circle chart shows how it splits between Jam'iya, Lammah and Qattah, the bars show your last 6 months, and below them is the list of each payment."),
        ("Can I change my turn in Jam'iya?",
         "Yes. Open your Jam'iya, tap the ⋯ menu, then Turns & swaps. Before the group starts you can pick or move to a free turn. If a turn is already taken, you can ask that member to swap with you."),
        ("Can I add a due date to my calendar?",
         "Yes. Tap the calendar icon at the top of the group screen. Benah only adds events to your calendar. It never reads what is in it."),
        ("How do I get reminders?",
         "Benah sends reminders for payments, invitations and turn requests. You can switch each one on or off in Preferences, using the icon at the top right of Profile.")
    ]

    @State private var openIndex: Int?
    @State private var showAsk = false

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                VStack(spacing: 0) {
                    ForEach(Array(questions.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Divider() }
                        QuestionRow(question: item.question, answer: item.answer,
                                    isOpen: Binding(
                                        get: { openIndex == index },
                                        set: { open in openIndex = open ? index : nil }))
                    }
                }
                .padding(.horizontal, Space.s16)
                .background(Color.benah.bgSurface,
                            in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

                Button { showAsk = true } label: {
                    HStack(spacing: Space.s12) {
                        Image(systemName: "questionmark.bubble")
                            .font(.body)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 32, height: 32)
                            .background(Color.benah.brandNavyTint,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ask a question")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("Didn't find your answer? Ask the team.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(Space.s16)
                    .background(Color.benah.bgSurface,
                                in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                }
                .buttonStyle(.plain)

                NavigationLink { MyQuestionsView() } label: {
                    HStack(spacing: Space.s12) {
                        Image(systemName: "text.bubble")
                            .font(.body)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 32, height: 32)
                            .background(Color.benah.brandNavyTint,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your questions")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("See what you asked and the replies.")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(Space.s16)
                    .background(Color.benah.bgSurface,
                                in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(Space.s20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Q&A")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Q&A")
        .sheet(isPresented: $showAsk) { AskQuestionView() }
    }
}

/// One question. Tap it to open or close the answer.
private struct QuestionRow: View {
    let question: String
    let answer: String
    @Binding var isOpen: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            Text(answer)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Space.s12)
        } label: {
            Text(question)
                .benahFont(.bodyMStrong)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.leading)
                .padding(.vertical, Space.s12)
        }
        .tint(Color.benah.brandNavy)
    }
}
