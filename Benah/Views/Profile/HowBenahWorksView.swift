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
         "Ask the group's host for the join code. Tap the key at the top of Home, or tap + in the Jam'iya, Qattah or Lammah tab and choose Join with a code. You'll see a preview of the group first. The first time, you also agree to the rules, and then you're in. The host doesn't need to approve."),
        ("Where are my invitations?",
         "On Home, tap the envelope at the top. You can accept or decline each one there."),
        ("How do I pay my share?",
         "Pay outside Benah first, by BenefitPay, bank transfer or cash. Then open the group, tap Record payment and choose how you paid. For BenefitPay and bank transfers, add the reference number and a screenshot or PDF. It counts once the person you paid confirms it."),
        ("What if my payment isn't confirmed?",
         "They get reminders. If they still don't confirm it, or say it didn't arrive, open the payment and tap Report a problem. Benah's team checks your proof and decides."),
        ("I marked someone as paid by mistake. What can I do?",
         "In a Qattah you can tap Undo for a few seconds. After that, tap the person's name in the Qattah, or open the payment in your Jam'iya, and report it. Benah's team can change it to not paid."),
        ("Can I change my turn in Jam'iya?",
         "Yes. Open your Jam'iya and tap the two arrows at the top to open Turns & swaps. Before it starts you can pick or move to a free turn. If a turn is already taken, you can ask that member to swap with you."),
        ("How do I split a receipt?",
         "In the Qattah tab, tap + and choose Custom split, then scan the receipt or add a photo or PDF. Check the items before you create it. Then everyone chooses what they had and pays only for that."),
        ("What do the buttons do when I slide a row left?",
         "They are shortcuts, such as Remind, Remove or Delete. You only see the ones you can use. You can also press and hold the row in most lists."),
        ("Where did my finished groups go?",
         "They're under Completed in the Jam'iya, Qattah or Lammah tab. Your payments stay in Payment history."),
        ("Where can I see what I have paid?",
         "Open Profile, then Payment history. Pick a month to see its total, how it splits between Jam'iya and Qattah, and each payment. Tap the chart at the top for your last 6 months. You can also set a monthly limit there."),
        ("How do I get reminders?",
         "Benah sends reminders for payments, invitations and turn requests. Choose which ones you get in Profile → Notifications."),
        ("Can I mute one group?",
         "Yes. Open the group, tap ⋯, then Mute. You won't get alerts from it, but its updates are still in your notifications. To turn it back on, tap Unmute, or open Profile → Muted groups."),
        ("Can I add a date to my calendar?",
         "Yes. In a Lammah, tap the calendar icon at the top. In a Jam'iya, tap ⋯, then Add to calendar. Benah only adds events to your calendar. It never reads what is in it."),
        ("I forgot my PIN. What do I do?",
         "On the lock screen, tap Forgot PIN? and enter your Benah password. Then choose a new PIN."),
        ("Something is wrong in a group. Who can help?",
         "Open the group, tap ⋯, then Report a problem. Choose the person or the group and say what happened. You can follow your report in the same place.")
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
