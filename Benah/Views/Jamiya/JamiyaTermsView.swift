// JamiyaTermsView.swift
// The words of the Jam'iya rules. The screens that show them are in GroupTermsView.swift.
// Draft text, reviewed by the team (see the "Jam'iya: ila Bank analysis" doc).

import Foundation

enum JamiyaTerms {
    static let all = GroupTerms(create: keyPoints(for: .create), join: keyPoints(for: .join),
                                mustKnow: mustKnow, rules: rules, sections: sections)

    /// Only what the last card (`mustKnow`) doesn't say.
    static func keyPoints(for purpose: GroupTerms.Purpose) -> [GroupTerms.Point] {
        switch purpose {
        case .create:
            [(.users, "You're the host", "You manage it and invite only people you trust."),
             (.calendar, "Everyone pays monthly", "Everyone pays on time every month until the last payout.")]
        case .join:
            [(.calendar, "You pay every month", "You'll pay on time every month until the last payout.")]
        }
    }

    /// The last card, just before agreeing.
    static let mustKnow = [
        "Benah doesn't move any money. You pay outside the app and only record it here.",
        "If you're more than 3 days late, the payment becomes a debt.",
        "You can't leave or be replaced after it starts.",
        "Benah can remind people, but can't make them pay. You accept that risk.",
    ]

    static let rules: [GroupTerms.Rules] = [
        (.card, "Paying", [
            "Benah doesn't move any money. You pay outside the app, then record it here.",
            "Each round, everyone else pays the receiver the full amount once, in one payment. No part payments.",
            "Record it with a reference and a screenshot or PDF. For cash, both are optional.",
            "Receivers: check your bank or BenefitPay, then confirm. You'll get reminders.",
            "Paid, but it isn't confirmed or they say it didn't arrive? Report it from the payment. Benah's team checks and decides.",
        ]),
        (.clock, "Missing a payment", [
            "You have 3 days after the due date, with reminders.",
            "After that, you owe the receiver. The next round still starts on its date.",
            "Anyone can choose to cover you. Then you owe them instead.",
        ]),
        (.receipt, "Money owed", [
            "Debts between the same two people cancel out.",
            "Repay with the same proof. The person owed confirms it, or can forgive the debt.",
            "It stays owed after the last round.",
        ]),
        (.swap, "Turns and leaving", [
            "With a debt, you can't move to an earlier turn.",
            "After the start, nobody can leave, be removed or be replaced.",
        ]),
    ]

    static let sections: [GroupTerms.Section] = [
        ("What Benah does", "Benah helps a group organise a Jam'iya: who pays, how much, when, and who receives each month. Benah is not a bank and is not part of the agreement between members."),
        ("Ending a Jam'iya", "The host can delete it before it starts. Once started, it runs until every member has received their payout."),
        ("The host", "The host sets the name, the monthly amount, the number of members (one turn each, one month per turn) and the start date. They can change them until someone else is invited or joins. After that, only the start date can change, and only if that day passed and the Jam'iya didn't start."),
        ("Members", "Each member chooses one free turn and may swap turns with another member if both agree. A member can leave before the start; after the start they stay until the last payout."),
        ("Your details", "The other members see your name and your turn. If you invite someone, you confirm they're happy for their details to be shared."),
        ("Using Benah fairly", "No fake accounts, no business use, no harassment. Benah can restrict an account that breaks these rules."),
        ("Changes", "We may update these terms; we'll show the new version in the app."),
        ("Questions or problems", "Use \"Report a problem\" in any Jam'iya."),
    ]
}
