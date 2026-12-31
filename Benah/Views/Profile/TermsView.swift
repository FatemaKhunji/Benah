// TermsView.swift
// Profile → Terms of use: the rules of using Benah in plain words. Also in the admin's profile.
// Four parts: the whole app, Jam'iya, Qattah and Lammah. In Profile each one opens with a tap,
// like Q&A; at sign-up they are all open. Edit the words in `wholeApp`, `qattah` and `lammah`;
// the Jam'iya words come from `JamiyaTerms`.
//
// 📘 Learning note: data-driven screens
// The screen draws whatever is in `parts`, so changing the terms never means changing the layout.

import SwiftUI

struct TermsView: View {
    /// Sign-up only: the tick box at the end of the terms ("I have read and agree"). Left out (nil)
    /// in Profile, where there is nothing to agree to and no tick box.
    var agreed: Binding<Bool>? = nil

    private struct Section: Identifiable {
        let title: String
        let paragraphs: [String]
        var id: String { title }
    }

    /// One row of the page, opened like a question in Q&A.
    private struct Part: Identifiable {
        let title: String
        let sections: [Section]
        var id: String { title }
    }

    private static let parts: [Part] = [
        Part(title: "The whole app", sections: wholeApp),
        Part(title: "Jam'iya", sections: jamiya),
        Part(title: "Qattah", sections: qattah),
        Part(title: "Lammah", sections: lammah)
    ]

    private static let wholeApp: [Section] = [
        Section(title: "About these terms", paragraphs: [
            "These terms explain how Benah works and what we expect from everyone who uses it. By creating an account and using Benah, you agree to them.",
        ]),
        Section(title: "What Benah is", paragraphs: [
            "Benah helps friends and family keep track of shared money: Jam'iya (savings circles), Lammah (get-togethers) and Qattah (splitting bills and collecting money).",
            "Benah does not hold, send or receive money. It is not a bank or a payment service. People pay each other outside Benah, for example with BenefitPay, a bank transfer or cash, and then record it in the app.",
            "Benah can't refund money paid to another member, but your payment history in Benah is a record you can use if something goes wrong. If you lose money to fraud, contact your bank straight away and report it to the Anti-Corruption and Economic and Electronic Security Directorate on 992."
        ]),
        Section(title: "Recording and confirming payments", paragraphs: [
            "When you record a payment, the person who should receive it is asked to check it. A payment only counts once they confirm that they received it.",
            "Only record a payment you really made. Only confirm a payment you really received. Check your bank or BenefitPay before you confirm, because you can't undo a confirmation yourself. If you confirmed one by mistake, report that payment.",
            "For BenefitPay and bank transfers you add a reference number and a screenshot or PDF. They are shown only to you, the person you paid and the group host, and to a Benah admin only while they handle a report about that payment. For cash, no proof is needed.",
            "Keep your own proof of what you paid too. Benah may sometimes have a mistake or not be available."
        ]),
        Section(title: "Reported payments", paragraphs: [
            "If you report a payment, a Benah administrator checks its details and any proof, and may decide that it was received or not received. Both people in the payment are told.",
            "An administrator can only do this for a payment that was reported, and never for one they made, received or host.",
            "This only changes the record in Benah. It doesn't move or return any money."
        ]),
        Section(title: "Your account", paragraphs: [
            "Give your real name and your own phone number, and keep your password and Benah PIN private. You are responsible for what happens in your account.",
            "One person, one account. Do not use another person's account or pretend to be someone else.",
            "Never share your password, your PIN or a code we send you by SMS, even with someone who says they are from Benah. If you think someone used your account, change your password in Profile → Privacy & security."
        ]),
        Section(title: "Groups", paragraphs: [
            "Be fair and honest with the people in your groups. A group host organises the group, but cannot change what others have paid or agreed to without their say.",
            "A Jam'iya, Lammah or Qattah is an agreement between its members. Benah helps you keep the records, but the agreement itself is between you and the other members.",
            "Only join groups with people you know and trust. In a Jam'iya, someone may pay late or stop paying. Benah can remind people, but it can't make them pay. You accept that risk.",
            "If you disagree with another member, try to sort it out together first. You can report a problem, but the Benah team can't get your money back."
        ]),
        Section(title: "What is not allowed", paragraphs: [
            "Do not record false payments, confirm payments you did not receive, harass other members, or use Benah for anything illegal.",
            "Do not use fake payment proof, create fake accounts or groups, send false reports, or try to get into someone else's account."
        ]),
        Section(title: "Reports", paragraphs: [
            "You can report a person or a group from inside the group. A Benah administrator looks at every report and may take no action, send a warning, restrict the account, or act on the group. You can follow your report under Report a problem in that group, and the person you reported isn't told who reported them.",
            "One exception: if you report that you marked a payment as received by mistake, the person who paid is told that you said so.",
            "Report only real problems, and say what happened."
        ]),
        Section(title: "Restrictions", paragraphs: [
            "A restricted account can't create or join groups, or accept invitations, for 7 days, 30 days, or until the restriction is lifted. You can still see your groups and record your payments. You can make one appeal for each restriction if you think it's wrong.",
            "We may restrict an account that breaks these terms even if nobody reported it. You get a notification when your account is restricted."
        ]),
        Section(title: "What we can do in a group", paragraphs: [
            "An administrator may remove a member or close a group. A group that is fake, harmful or only a test may be deleted. It then disappears for everyone and can't be brought back.",
            "You get a notification if you are removed, or if your group is closed or deleted.",
            "Once a Jam'iya has started, we can't remove its members, close it or delete it. We can't delete a Qattah that members have already paid into."
        ]),
        Section(title: "Groups under review", paragraphs: [
            "If a group has a problem, the Benah team may put it under review. Nobody new can join it until the review ends. Its members see a banner, and payments and turns carry on as usual.",
            "The host can't delete a group while it is under review or has an open report."
        ]),
        Section(title: "Pausing features", paragraphs: [
            "To protect members, for example during a scam or a technical problem, the Benah team may pause some features for a while, such as creating or joining groups. Your existing groups keep working, and you'll see a message saying what is paused and until when."
        ]),
        Section(title: "Your information", paragraphs: [
            "Benah keeps the information needed to run your groups: your name, phone number, email if you add one, your groups, the payments you record with their proof, and the reports and questions you send.",
            "Your Benah PIN is stored on your phone only. You can change your name and email in Profile → Personal details, choose which notifications you get in Profile → Notifications, and mute a group from its ⋯ menu.",
            "If you allow it, Benah checks which of your contacts use the app. Your contacts aren't saved. Other people who have your number can also see that you use Benah.",
            "Your information is stored with Firebase, a service from Google, and may be kept outside Bahrain. Firebase also records which screens and features are used, so we can see how Benah is used. We don't add your name or number to that."
        ]),
        Section(title: "Who can see your information", paragraphs: [
            "People in your groups can see your name and what you do in the group, such as your turn, your answers and your payments. They may also see your phone number.",
            "Benah administrators can see your name, phone number, email, groups, payment records, reports and questions, so they can manage groups, review reports and answer you. They can't see your password or your PIN.",
            "What administrators do, such as a warning, a restriction or closing a group, is saved in a log for the Benah team."
        ]),
        Section(title: "Deleting your account", paragraphs: [
            "You can delete your account in Profile → Privacy & security. You can't while you host an open group, are in a running Jam'iya, or have money in an open Qattah. You also can't while your account is restricted or we are looking at a report about you.",
            "You leave any Jam'iya that hasn't started yet. Your place and turn are free again and the host is told.",
            "Your login, profile, notifications and lists are removed, and groups show you as \"Deleted member\". The Benah team can see your name and the date you deleted your account for 30 days.",
            "Some records stay because other people may need them: payments and their proof, reports, and the log of what administrators did. Reports and the log can still show your name."
        ]),
        Section(title: "Your rights", paragraphs: [
            "Bahrain's Personal Data Protection Law (Law No. 30 of 2018) gives you rights over your personal information. For example, you can ask what is kept about you, and ask to correct or delete information that is wrong or shouldn't be kept.",
            "To ask us, use Q&A in your profile. The law also lets you complain to the authority responsible for it."
        ]),
        Section(title: "Changes and questions", paragraphs: [
            "We may update these terms as Benah grows. If something important changes, we will tell you in the app.",
            "Questions? Use Q&A in your profile and ask the Benah Team."
        ])
    ]

    /// The same words as the rules shown before joining a Jam'iya (`JamiyaTerms`), so the two
    /// can't say different things. Left out: what "The whole app" already says.
    private static let jamiya: [Section] = {
        let alreadySaid = ["What Benah does", "Using Benah fairly", "Changes", "Questions or problems"]
        return JamiyaTerms.rules.map { Section(title: $0.title, paragraphs: $0.rules) }
            + JamiyaTerms.sections.filter { !alreadySaid.contains($0.title) }
                .map { Section(title: $0.title, paragraphs: [$0.text]) }
    }()

    private static let qattah: [Section] = [
        Section(title: "Sharing a cost", paragraphs: [
            "The host starts a Qattah to split a bill or to collect money for something. In a split, each person owes a share. In a collection, people give towards it.",
            "Check your share or your items before you pay. If something looks wrong, talk to the host first."
        ]),
        Section(title: "Paying", paragraphs: [
            "You pay the host outside Benah, then record it here. It only counts once the host confirms that they received it."
        ]),
        Section(title: "Leaving", paragraphs: [
            "You can leave a collection. What you already gave stays in it, and so do its payment records. If a payment is waiting for the host, wait for their answer first.",
            "You can't leave a split, because everyone in it owes a share."
        ]),
        Section(title: "Closing a Qattah", paragraphs: [
            "A Qattah closes by itself once everything is paid. To close it earlier, the host needs everyone who paid to agree.",
            "A collection with no target has nothing to reach, so the host can close it at any time."
        ])
    ]

    private static let lammah: [Section] = [
        Section(title: "Planning together", paragraphs: [
            "The host invites people, and the group chooses the day and the place by sharing free days and voting. On a tie, the host can decide.",
            "Answer honestly and on time, because the others plan around your answers."
        ]),
        Section(title: "The host", paragraphs: [
            "The host can remove people, and can delete the Lammah. Everyone in it is told if it is cancelled."
        ]),
        Section(title: "Leaving", paragraphs: [
            "You can decline an invitation or leave, and your answers are removed. A host who leaves hands the Lammah to someone else who has joined."
        ]),
        Section(title: "Costs", paragraphs: [
            "Shared costs are split between everyone coming. A child under 12 counts as half a share. Some extras are paid only by the people who choose them.",
            "When costs are collected, it happens in a Qattah, and the Qattah terms apply. Benah doesn't book or pay for places."
        ])
    ]

    /// The part that is open now; opening another one closes it.
    @State private var openPart: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s24) {
                Text("Last updated: December 2026")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                if agreed == nil {
                    foldedParts
                } else {
                    // Sign-up: everything is open, so nobody agrees to terms they weren't shown.
                    ForEach(Self.parts) { part in
                        VStack(alignment: .leading, spacing: Space.s16) {
                            Text(part.title)
                                .benahFont(.title2)
                                .foregroundStyle(Color.benah.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                            sectionList(part.sections)
                        }
                    }
                }

                // The last thing in the terms, so it can only be reached by reading down to it.
                if let agreed {
                    Button { agreed.wrappedValue.toggle() } label: {
                        HStack(alignment: .top, spacing: Space.s12) {
                            Image(systemName: agreed.wrappedValue ? "checkmark.square.fill" : "square")
                                .font(.title3)
                                .foregroundStyle(agreed.wrappedValue ? Color.benah.brandNavy : Color.benah.textSecondary)
                            Text("I have read and agree to Benah's Terms of Use.")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.s16)
                        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(agreed.wrappedValue ? "Ticked" : "Not ticked")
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

    /// Profile: one card with a row for each part, like Q&A.
    private var foldedParts: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.parts.enumerated()), id: \.element.id) { index, part in
                if index > 0 { Divider() }
                DisclosureGroup(isExpanded: Binding(
                    get: { openPart == part.id },
                    set: { open in openPart = open ? part.id : nil })) {
                    sectionList(part.sections)
                        .padding(.bottom, Space.s12)
                } label: {
                    Text(part.title)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                        .padding(.vertical, Space.s12)
                }
                .tint(Color.benah.brandNavy)
            }
        }
        .padding(.horizontal, Space.s16)
        .background(Color.benah.bgSurface,
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func sectionList(_ sections: [Section]) -> some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("\(index + 1). \(section.title)")
                        .benahFont(.bodyMStrong)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
