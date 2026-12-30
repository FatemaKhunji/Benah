// TermsView.swift
// Profile → Terms of use: the rules of using Benah in plain words. Also in the admin's profile.
// The text is a list of (title, paragraphs) in `sections`: edit the words there.
//
// 📘 Learning note: data-driven screens
// The screen draws whatever is in `sections`, so changing the terms never means changing the layout.

import SwiftUI

struct TermsView: View {
    private struct Section: Identifiable {
        let title: String
        let paragraphs: [String]
        var id: String { title }
    }

    private static let sections: [Section] = [
        Section(title: "About these terms", paragraphs: [
            "These terms explain how Benah works and what we expect from everyone who uses it. By creating an account and using Benah, you agree to them.",
            "Benah is made by the Benah Team."
        ]),
        Section(title: "What Benah is", paragraphs: [
            "Benah helps friends and family keep track of shared money: Jam'iya (savings circles), Lammah (get-togethers) and Qattah (splitting bills and collecting money).",
            "Benah does not hold, send or receive money. It is not a bank or a payment service. People pay each other outside Benah, for example with BenefitPay, a bank transfer or cash, and then record it in the app."
        ]),
        Section(title: "Recording and confirming payments", paragraphs: [
            "When you record a payment, the person who should receive it is asked to check it. A payment only counts once they confirm that they received it.",
            "Only record a payment you really made. Only confirm a payment you really received. Check your bank or BenefitPay before you confirm, because a confirmation cannot be undone.",
            "For BenefitPay and bank transfers you add a reference number and a screenshot. They are shown only to you, the person you paid and the group host, and to a Benah admin only while they handle a report about that payment. For cash, no proof is needed."
        ]),
        Section(title: "Your account", paragraphs: [
            "Give your real name and your own phone number, and keep your password and Benah PIN private. You are responsible for what happens in your account.",
            "One person, one account. Do not use another person's account or pretend to be someone else."
        ]),
        Section(title: "Groups", paragraphs: [
            "Be fair and honest with the people in your groups. A group host organises the group, but cannot change what others have paid or agreed to without their say.",
            "A Jam'iya, Lammah or Qattah is an agreement between its members. Benah helps you keep the records, but the agreement itself is between you and the other members."
        ]),
        Section(title: "What is not allowed", paragraphs: [
            "Do not record false payments, confirm payments you did not receive, harass other members, or use Benah for anything illegal.",
            "If something goes wrong in a group, use Report a problem. Reports are anonymous to the group: the person you report is not told who sent it."
        ]),
        Section(title: "How the Benah Team keeps Benah safe", paragraphs: [
            "When a report comes in, the Benah Team may look at the group's records and then warn a member, remind the host, or put a group under review while they check it.",
            "If someone breaks these terms, the Benah Team may restrict their account for 7 days, 30 days or until it is lifted. A restricted account can still see its groups and pay what it owes, but cannot create, join or accept new groups. You are told by a notification, and you can send an appeal.",
            "To stop scams or fix a problem in the app, the Benah Team may pause creating or joining in Jam'iya, Lammah or Qattah for a while, sometimes only for new accounts. The tab shows why and until when. Existing groups, payments and history always keep working.",
            "Every action by the Benah Team is saved with the admin's name, so it can be checked later."
        ]),
        Section(title: "Your information", paragraphs: [
            "Benah keeps the information needed to run your groups: your name, phone number, email if you add one, your groups, and the payments you record.",
            "Your Benah PIN is stored on your phone only. You can change your details in Profile → Personal details, and you can choose which notifications you get in Preferences."
        ]),
        Section(title: "Changes and questions", paragraphs: [
            "We may update these terms as Benah grows. If something important changes, we will tell you in the app.",
            "Questions? Use Q&A in your profile and ask the Benah Team."
        ])
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                Text("Last updated: December 2026")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                ForEach(Self.sections) { section in
                    VStack(alignment: .leading, spacing: Space.s8) {
                        Text(section.title)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.paragraphs, id: \.self) { paragraph in
                            Text(paragraph)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
            }
            .padding(Space.s20)
            .padding(.bottom, 80) // room for the floating tab bar
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Terms of use")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Terms of use")
    }
}
