// QattahTerms.swift
// The words of the Qattah rules. The screens that show them are in GroupTermsView.swift.
// Every line says what the app really does: change it here when that changes.

import Foundation

enum QattahTerms {
    static let all = GroupTerms(
        create: [
            (.users, "You're the host", "You organise it. Add only people who know what the money is for."),
            (.card, "People pay you", "They pay you outside Benah and record it. You check your bank, then confirm what you received."),
        ],
        join: [
            (.card, "You pay the host", "Your payment counts once the host confirms they received it."),
            (.gift, "You know what you pay", "In a collection you choose how much to give. On a receipt you pay for the items you choose."),
        ],
        mustKnow: [
            "Benah doesn't move any money. You pay outside the app and only record it here.",
            "Only record money you really paid, and only confirm money you really received.",
            "In a split, everyone added owes their share and can't leave it themselves.",
            "Benah can remind people, but can't make them pay or give money back. You accept that risk.",
        ],
        rules: [
            (.card, "Paying", [
                "Check your share or your items before you pay. If something looks wrong, talk to the host first.",
                "Pay the host outside Benah, then record it in the Qattah.",
                "BenefitPay and bank transfers need a reference and a screenshot or PDF. For cash, both are optional.",
                "The host checks that the money arrived. Your payment counts once they confirm it.",
                "If the host didn't receive it, you're told. Check it, then record it again.",
                "You can have one payment waiting at a time.",
            ]),
            (.receipt, "Splitting a bill", [
                "People are added straight away, and each person owes their share.",
                "The host paid the bill, so their own part counts as paid.",
                "On a scanned receipt, everyone chooses what they had. Confirmed items are kept for you.",
                "Everyone in a split can see each person's share and who has paid.",
                "You can't leave a split. If you were added by mistake, ask the host to remove you.",
            ]),
            (.gift, "Collecting money", [
                "You're invited first, and can accept or decline.",
                "Giving is voluntary. You choose how much.",
                "The app shows how much you gave only to you and the host. You can hide it from the ⋯ menu; the host still sees it when checking your payment.",
                "You can leave while it's open. What you gave stays in it and isn't paid back.",
                "If a payment is waiting for the host, you can leave once they answer it.",
            ]),
            (.users, "The host", [
                "The host can add or remove people until someone else has paid.",
                "In an equal or custom split, the host can mark someone as paid in cash. That person is told and gets a receipt.",
                "The host can remind people who haven't paid their share, once an hour.",
            ]),
            (.lock, "Closing it", [
                "A split closes when everyone has paid. A collection with a target closes when it reaches it.",
                "To close it earlier, everyone who paid and is still in it must agree. A collection without a target can be ended by the host at any time.",
                "To close it themselves, the host must answer every waiting payment first.",
                "A closed Qattah can't be opened again. Your payments stay in Payment history.",
            ]),
        ],
        sections: [
            ("What Benah does", "Benah helps a group split a bill or collect money: who is in it, how much, and who has paid. Benah is not a bank and is not part of the agreement between the people in it."),
            ("Your details", "The people in a Qattah see your name. Your payment reference and proof are for you and the host. Benah's team can also look at them, to help with a problem."),
            ("Using Benah fairly", "No false payments, no fake accounts, no business use, no harassment. Benah can restrict an account that breaks these rules."),
            ("Changes", "We may update these rules; we'll show the new version in the app."),
            ("Questions or problems", "Use \"Report a problem\" in the ⋯ menu of any Qattah."),
        ])
}
