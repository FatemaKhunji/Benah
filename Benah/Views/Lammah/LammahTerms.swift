// LammahTerms.swift
// The words of the Lammah rules. The screens that show them are in GroupTermsView.swift.
// Every line says what the app really does: change it here when that changes.

import Foundation

enum LammahTerms {
    static let all = GroupTerms(
        create: [
            (.users, "You're the host", "You invite people and lead the plan: the days, the place and any costs."),
            (.vote, "Everyone helps decide", "People share the days they're free, and vote when there's more than one choice. If it's a tie, you choose."),
        ],
        join: [
            (.calendar, "Say when you're free", "Mark your days, and vote when there's a vote. The host can go on without people who haven't answered."),
        ],
        mustKnow: [
            "When you join, you're counted as coming. If you can't make it, leave the Lammah.",
            "The others can see which days suit you.",
            "The host can change the days or places, and a vote may start again.",
            "A place can cost money, and you may be asked to pay a share. Benah only keeps the plan: it doesn't move money or book the place.",
        ],
        rules: [
            (.calendar, "Choosing the day", [
                "The host offers days. You mark the ones you're free, or say none work or you're not sure yet.",
                "If you're not sure yet, nobody waits for you and you don't vote.",
                "The host can move on without people who haven't answered. You can still take part in the next step.",
                "One day that suits everyone who answered is chosen by itself. Several days can go to a vote.",
                "If the votes are tied, the host chooses. That choice is final, even if it doesn't suit everyone.",
            ]),
            (.pin, "Choosing the place", [
                "The host can choose the place first, or let the group vote on it after the day is set.",
                "While a vote on the place is open, you can suggest one too.",
                "Benah doesn't book the place. The host does that.",
            ]),
            (.card, "Costs", [
                "The host adds the costs. You see them in the Lammah.",
                "Costs are shared equally, or children under 12 pay half. Tell the group how many you're bringing.",
                "Some extras are optional. You only share the ones you join.",
                "The host can collect the money in a Qattah. You pay outside Benah and record it there.",
            ]),
            (.users, "The host", [
                "The host can change the days or places, and a vote may start again.",
                "The host can remove someone until the Lammah is over. Their days and votes are removed, and they're told.",
                "The host can delete the Lammah, unless Benah is checking a report about it. Everyone who joined is told.",
            ]),
            (.logout, "Leaving", [
                "You can decline an invitation. When you join, you're counted as coming.",
                "If you can't make it, you can leave until it's over. Your days and votes are removed.",
                "A host who leaves hands the Lammah to another member first.",
                "If only one person is left, the Lammah closes by itself.",
                "Leaving a Lammah doesn't change what you owe in a Qattah.",
            ]),
        ],
        sections: [
            ("What Benah does", "Benah helps a group plan a get-together: who is coming, when, where and what it costs. Benah doesn't organise the event and isn't responsible for the place."),
            ("Your details", "The people in a Lammah see your name, which days suit you and how many children you're bringing. If you invite someone, you confirm they're happy for their details to be shared."),
            ("Using Benah fairly", "No fake accounts, no business use, no harassment. Benah can restrict an account that breaks these rules."),
            ("Changes", "We may update these rules; we'll show the new version in the app."),
            ("Questions or problems", "Use \"Report a problem\" in the ⋯ menu of any Lammah."),
        ])
}
