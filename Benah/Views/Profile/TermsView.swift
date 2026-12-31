// TermsView.swift
// Profile → Terms of use: the rules of using Benah in plain words. Also in the admin's profile.
// The text is a list of (title, paragraphs) in `sections`: edit the words there.
//
// 📘 Learning note: data-driven screens
// The screen draws whatever is in `sections`, so changing the terms never means changing the layout.

import SwiftUI

struct TermsView: View {
    /// Sign-up only: set to true once the person has scrolled to the very end of the terms.
    /// Left out (nil) in Profile, where there is nothing to agree to.
    var reachedEnd: Binding<Bool>? = nil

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
            "Benah does not hold, send or receive money. It is not a bank or a payment service. People pay each other outside Benah, for example with BenefitPay, a bank transfer or cash, and then record it in the app.",
            "Benah can't refund money paid to another member, but your payment history in Benah is a record you can use if something goes wrong. If you lose money to fraud, contact your bank straight away and report it to the Anti-Economic Crimes Directorate on 992."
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
            "Do not record false payments, confirm payments you did not receive, harass other members, or use Benah for anything illegal."
        ]),
        Section(title: "Reports", paragraphs: [
            "You can report a person or a group from inside the group. A Benah administrator looks at every report and may take no action, send a warning, restrict the account, or act on the group. You're told when your report has been dealt with, and the person you reported isn't told who reported them."
        ]),
        Section(title: "Restrictions", paragraphs: [
            "A restricted account can't create or join groups, or accept invitations, for 7 days, 30 days, or until the restriction is lifted. You can still see your groups and record your payments. You can make one appeal for each restriction if you think it's wrong."
        ]),
        Section(title: "Groups under review", paragraphs: [
            "If a group has a problem, the Benah team may put it under review. Nobody new can join it until the review ends. Its members see a banner, and payments and turns carry on as usual."
        ]),
        Section(title: "Pausing features", paragraphs: [
            "To protect members, for example during a scam or a technical problem, the Benah team may pause some features for a while, such as creating or joining groups. Your existing groups keep working, and you'll see a message saying what is paused and until when."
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
        // True when the bottom of the text is on screen. A short text that fits has no scrolling, so it counts too.
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 24
        } action: { _, atEnd in
            if atEnd, reachedEnd?.wrappedValue == false { reachedEnd?.wrappedValue = true }
        }
        .benahScreenBackground()
        .navigationTitle("Terms of use")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Terms of use")
    }
}
