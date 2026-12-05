// SampleData+Qattah.swift
// Task Q1 (Ghufran Shehab): sample Qattahs from the Figma "QattahHome" screen,
// so every section of the Qattah home has something to show without Firebase.
// Fatima Ahmed (u_fatima) is the signed-in sample user.

import Foundation

extension SampleData {
    private static func daysAgo(_ n: Int) -> Date {
        Date.now.addingTimeInterval(-Double(n) * 86_400)
    }

    static let qattahSamples: [Qattah] = [
        // Needs your action: Maryam's receipt, Fatima hasn't picked her items yet.
        Qattah(id: "q_saffron_sample", title: "Saffron & Sea dinner", kind: .itemised, hostId: "u_maryam",
               participantIds: ["u_maryam", fatima.id, "u_sara", "u_layla"],
               total: Money(fils: 38_500),
               items: [
                   ReceiptItem(id: "i1", name: "Grilled hammour", unitPrice: Money(fils: 9_500), claimedBy: ["u_maryam"]),
                   ReceiptItem(id: "i2", name: "Machboos", unitPrice: Money(fils: 7_000), claimedBy: ["u_sara"]),
                   ReceiptItem(id: "i3", name: "Mixed grill", unitPrice: Money(fils: 12_000)),
                   ReceiptItem(id: "i4", name: "Fresh juice", unitPrice: Money(fils: 2_500), quantity: 4),
               ],
               createdAt: daysAgo(0)),

        // Needs your action: Ali's equal split, Fatima hasn't paid.
        Qattah(id: "q_bbq", title: "Beach BBQ", kind: .equal, hostId: "u_ali",
               participantIds: ["u_ali", fatima.id, "u_omar", "u_yousif"],
               total: Money(dinars: 32),
               shares: ["u_ali": Money(dinars: 8), fatima.id: Money(dinars: 8),
                        "u_omar": Money(dinars: 8), "u_yousif": Money(dinars: 8)],
               paid: ["u_ali": Money(dinars: 8), "u_omar": Money(dinars: 8)],
               createdAt: daysAgo(1)),

        // You organise: equal split.
        Qattah(id: "q_villa", title: "Eid weekend villa", kind: .equal, hostId: fatima.id,
               participantIds: [fatima.id, "u_ahmed", "u_ali", "u_noor", "u_zainab", "u_layla"],
               total: Money(dinars: 240),
               shares: [fatima.id: Money(dinars: 40), "u_ahmed": Money(dinars: 40), "u_ali": Money(dinars: 40),
                        "u_noor": Money(dinars: 40), "u_zainab": Money(dinars: 40), "u_layla": Money(dinars: 40)],
               paid: [fatima.id: Money(dinars: 40), "u_ahmed": Money(dinars: 40),
                      "u_noor": Money(dinars: 40), "u_layla": Money(dinars: 40)],
               createdAt: daysAgo(2)),

        // You organise: costs of a Lammah, linked to it.
        Qattah(id: "q_campcosts", title: "Family Winter Camp costs", kind: .equal, hostId: fatima.id,
               participantIds: [fatima.id, "u_ahmed", "u_noor", "u_zainab", "u_layla"],
               total: Money(dinars: 260),
               shares: [fatima.id: Money(dinars: 52), "u_ahmed": Money(dinars: 52), "u_noor": Money(dinars: 52),
                        "u_zainab": Money(dinars: 52), "u_layla": Money(dinars: 52)],
               paid: [fatima.id: Money(dinars: 52), "u_ahmed": Money(dinars: 52)],
               linkedLammahId: "l_winter",
               createdAt: daysAgo(3)),

        // You organise: target collection for a gift.
        Qattah(id: "q_gift", title: "Retirement gift for Mrs. Huda", kind: .target, hostId: fatima.id,
               participantIds: [fatima.id, "u_hasan", "u_maryam", "u_omar", "u_sara", "u_mona"],
               target: Money(dinars: 120),
               paid: [fatima.id: Money(dinars: 20), "u_hasan": Money(dinars: 25),
                      "u_maryam": Money(dinars: 20), "u_sara": Money(dinars: 20)],
               createdAt: daysAgo(4)),

        // You take part in: Hasan's flexible collection.
        Qattah(id: "q_ramadan", title: "Ramadan food baskets", kind: .flexible, hostId: "u_hasan",
               participantIds: ["u_hasan", fatima.id, "u_zainab", "u_omar"],
               paid: ["u_hasan": Money(dinars: 20), "u_zainab": Money(dinars: 15)],
               createdAt: daysAgo(5)),

        // Completed: everyone paid and Omar closed it.
        Qattah(id: "q_lunch", title: "Office lunch", kind: .equal, hostId: "u_omar",
               participantIds: ["u_omar", fatima.id, "u_hasan"],
               status: .closed,
               total: Money(dinars: 18),
               shares: ["u_omar": Money(dinars: 6), fatima.id: Money(dinars: 6), "u_hasan": Money(dinars: 6)],
               paid: ["u_omar": Money(dinars: 6), fatima.id: Money(dinars: 6), "u_hasan": Money(dinars: 6)],
               createdAt: daysAgo(12)),
    ]
}
