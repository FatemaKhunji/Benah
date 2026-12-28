// BenahTermsView.swift
// Task A2 / X2-X5 (Sarah Aljannusani): Benah's terms, shown at sign-up ("By creating an
// account, you agree to Benah's terms") so members know from the start how Benah keeps
// groups safe: money, reports, restrictions and pausing features (tutor feedback, 27 Dec).
// The team adds its own sections here.

import SwiftUI

struct BenahTermsView: View {
    @Environment(\.dismiss) private var dismiss

    /// Each part: a title and what it says.
    static let sections: [(title: String, text: String)] = [
        ("Money",
         "Benah helps you organise your Jam'iya, Lammah and Qattah, but it never holds or moves your money. Payments happen between members, outside the app. Benah can't refund money paid to another member, but your payment history in Benah is a record you can use if something goes wrong. If you lose money to fraud, contact your bank straight away and report it to the Anti-Economic Crimes Directorate on 992."),
        ("Reports",
         "You can report a person or a group from inside the group. A Benah administrator looks at every report and may take no action, send a warning, restrict the account, or act on the group. You're told when your report has been dealt with, and the person you reported isn't told who reported them."),
        ("Restrictions",
         "A restricted account can't create or join groups, or accept invitations, for 7 days, 30 days, or until the restriction is lifted. You can still see your groups and record your payments. You can make one appeal for each restriction if you think it's wrong."),
        ("Groups under review",
         "If a group has a problem, the Benah team may put it under review. Nobody new can join it until the review ends. Its members see a banner, and payments and turns carry on as usual."),
        ("Pausing features",
         "To protect members, for example during a scam or a technical problem, the Benah team may pause some features for a while, such as creating or joining groups. Your existing groups keep working, and you'll see a message saying what is paused and until when."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s20) {
                    Text("Keeping Benah safe")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                    ForEach(Self.sections, id: \.title) { part in
                        VStack(alignment: .leading, spacing: Space.s4) {
                            Text(part.title)
                                .benahFont(.title3)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(part.text)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(Space.s20)
                .frame(maxWidth: 700, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .benahScreenBackground()
            .navigationTitle("Benah terms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
