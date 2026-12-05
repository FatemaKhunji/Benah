// SampleData.swift
// The people and groups from the Figma prototype, used when Firebase is not set
// up and in SwiftUI previews. Names and numbers are fictional (see Figma Read Me).
//
// Sample login (same as the prototype):
//   Fatima Ahmed   +973 3912 3456   code 482915
//   Khalid Nasser  +973 3301 2210   code 482915   (demo account for admin restrictions)

import Foundation

enum SampleData {
    static let otpCode = "482915"

    // MARK: Users

    static let fatima = AppUser(id: "u_fatima", firstName: "Fatima", surname: "Ahmed",
                                phone: "39123456", email: "fatima.ahmed@example.com", isEmailVerified: true)
    static let khalid = AppUser(id: "u_khalid", firstName: "Khalid", surname: "Nasser", phone: "33012210")

    /// The account the app opens with in sample mode: someone who has just signed up,
    /// so it has a profile and nothing else (no groups, people or notifications).
    /// Everything on Home then comes from what this user actually does in the app.
    static let newAccount = AppUser(id: "u_alrafaei", firstName: "Fatima", surname: "Alrafaei",
                                    phone: "39990001")

    /// Other members, as listed in the Figma "yourPeople/…" variables.
    static let members: [AppUser] = [
        ("u_ahmed", "Ahmed", "Saleh"), ("u_ali", "Ali", "Mansoor"), ("u_hasan", "Hasan", "Jaffar"),
        ("u_huda", "Huda", "Kamal"), ("u_layla", "Layla", "Hasan"), ("u_maryam", "Maryam", "Ali"),
        ("u_mohammed", "Mohammed", "Khalaf"), ("u_mona", "Mona", "Jasim"), ("u_noor", "Noor", "Abdulla"),
        ("u_omar", "Omar", "Khalil"), ("u_sara", "Sara", "Mohammed"), ("u_yousif", "Yousif", "Al-Mahroos"),
        ("u_zainab", "Zainab", "Isa"),
    ].enumerated().map { index, item in
        AppUser(id: item.0, firstName: item.1, surname: item.2, phone: "3600\(String(format: "%04ld", index + 1))")
    }

    static var allUsers: [AppUser] { [fatima, khalid, newAccount] + members }

    static func user(_ id: String) -> AppUser? { allUsers.first { $0.id == id } }

    // MARK: Dates

    private static func days(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    private static func minutes(_ n: Int) -> Date {
        Date.now.addingTimeInterval(TimeInterval(n * 60))
    }

    // MARK: Groups

    static let familyCircle = Jamiya(
        id: "j_family", name: "Family Circle", description: "Monthly family savings",
        hostId: fatima.id,
        memberIds: [fatima.id, "u_ahmed", "u_ali", "u_noor", "u_zainab"],
        memberCount: 5, monthlyContribution: Money(dinars: 50), status: .active, joinCode: "FAM482",
        startDate: days(-10),
        turns: [fatima.id: 3, "u_ahmed": 1, "u_ali": 2, "u_noor": 4, "u_zainab": 5],
        currentRound: 1, paidThisRound: ["u_noor": true, "u_zainab": true]
    )

    static let officeCircle = Jamiya(
        id: "j_office", name: "Office Circle", description: "Colleagues saving together",
        hostId: "u_hasan", memberIds: ["u_hasan", fatima.id, "u_maryam", "u_omar"],
        memberCount: 6, monthlyContribution: Money(dinars: 40), status: .waiting, joinCode: "OFC731"
    )

    static let winterCamp = Lammah(
        id: "l_winter", title: "Family Winter Camp", hostId: fatima.id,
        participantIds: [fatima.id, "u_ahmed", "u_noor", "u_zainab", "u_layla"],
        approach: .dateFirst, stage: .dateVote, joinCode: "CAMP28",
        candidateDates: [days(3), days(4), days(10), days(11)]
    )

    static let padelNight = Qattah(
        id: "q_padel", title: "Weekend padel", kind: .equal, hostId: fatima.id,
        participantIds: [fatima.id, "u_ahmed", "u_noor", "u_omar"],
        total: Money(dinars: 24),
        shares: [fatima.id: Money(dinars: 6), "u_ahmed": Money(dinars: 6), "u_noor": Money(dinars: 6), "u_omar": Money(dinars: 6)],
        paid: [fatima.id: Money(dinars: 6), "u_omar": Money(dinars: 6)]
    )

    // MARK: Seeding

    static func seed(into store: SampleDataStore) {
        for user in allUsers { store.setSync(user, at: FirestorePath.user(user.id)) }

        // Fatima's "Your people"
        for member in members {
            let person = Person(id: member.id, name: member.fullName, phone: member.phone, userId: member.id)
            store.setSync(person, at: "\(FirestorePath.people(of: fatima.id))/\(person.id)")
        }
        store.setSync(SavedGroup(id: "g_ahmed", name: "Ahmed family",
                                 personIds: ["u_ahmed", "u_ali", "u_noor", "u_zainab", "u_layla", "u_mona"]),
                      at: "\(FirestorePath.savedGroups(of: fatima.id))/g_ahmed")

        store.setSync(familyCircle, at: "\(FirestorePath.jamiyas)/\(familyCircle.id)")
        store.setSync(officeCircle, at: "\(FirestorePath.jamiyas)/\(officeCircle.id)")
        seedJamiyaExtras(into: store)
        store.setSync(winterCamp, at: "\(FirestorePath.lammahs)/\(winterCamp.id)")
        store.setSync(padelNight, at: "\(FirestorePath.qattahs)/\(padelNight.id)")

        // Times are relative to now, so the H2 list shows a "Today" and an "Earlier" section
        // (except in the first hour and a half after midnight).
        let notifications: [AppNotification] = [
            AppNotification(id: "n1", kind: .joinRequest, module: .jamiya,
                            title: "Yousif Al-Mahroos wants to join Family Circle",
                            body: "Used your join code", groupId: familyCircle.id,
                            createdAt: minutes(-20)),
            AppNotification(id: "n2", kind: .invitation, module: .jamiya,
                            title: "Hasan Jaffar invited you to Office Circle",
                            body: "Jam'iya · BHD 40.000 a month", groupId: officeCircle.id,
                            createdAt: minutes(-45)),
            AppNotification(id: "n3", kind: .voteOpen, module: .lammah,
                            title: "Voting is open: Family Winter Camp",
                            body: "4 date options", groupId: winterCamp.id,
                            createdAt: minutes(-70)),
            AppNotification(id: "n4", kind: .reminder, module: .qattah,
                            title: "Weekend padel: 2 people still to pay",
                            body: "Ahmed Saleh and Noor Abdulla", groupId: padelNight.id,
                            createdAt: minutes(-95)),
            AppNotification(id: "n5", kind: .paymentReceived, module: .jamiya,
                            title: "Zainab Isa paid round 1", body: "Family Circle", groupId: familyCircle.id,
                            isRead: true, createdAt: minutes(-60 * 26)),
            AppNotification(id: "n6", kind: .general, module: .jamiya,
                            title: "Family Circle has started", body: "Jam'iya · BHD 50.000 a month",
                            groupId: familyCircle.id, isRead: true, createdAt: minutes(-60 * 28)),
        ]
        for n in notifications { store.setSync(n, at: "\(FirestorePath.notifications(of: fatima.id))/\(n.id)") }

        // Khalid is staff-free; the admin account for the admin view is created in that feature.
    }
}

// MARK: - Extra Jam'iya samples (feature/jamiya)
// So every Jam'iya screen can be tried without Firebase:
//   • Noor asks Fatima to swap turns in Family Circle  → incoming swap request
//   • Summer Circle 2025 (completed)                    → completed summary
//   • Eid Savings, code EID-5K2P (Fatima not a member)  → Join with code
//   • Friends Circle (Fatima hosts, everyone's in) → starts by itself in 3 days

extension SampleData {
    static let summerCircle = Jamiya(
        id: "j_summer", name: "Summer Circle 2025", description: "Saving for the summer holidays",
        hostId: "u_huda", memberIds: ["u_huda", "u_sara", "u_maryam", fatima.id, "u_ali", "u_zainab"],
        memberCount: 6, monthlyContribution: Money(dinars: 40), status: .completed, joinCode: "SUM-4H8R",
        startDate: days(-330),
        turns: ["u_huda": 1, "u_sara": 2, "u_maryam": 3, fatima.id: 4, "u_ali": 5, "u_zainab": 6],
        currentRound: 6
    )

    static let eidSavings = Jamiya(
        id: "j_eid", name: "Eid Savings", description: "Saving together for Eid gifts",
        hostId: "u_maryam", memberIds: ["u_maryam", "u_hasan", "u_sara"],
        memberCount: 6, monthlyContribution: Money(dinars: 30), status: .waiting, joinCode: "EID-5K2P",
        turns: ["u_maryam": 1, "u_hasan": 4]
    )

    static let friendsCircle = Jamiya(
        id: "j_friends", name: "Friends Circle", description: "Everyone's in: it starts by itself on the start date",
        hostId: fatima.id, memberIds: [fatima.id, "u_maryam", "u_hasan"],
        memberCount: 3, monthlyContribution: Money(dinars: 20), status: .waiting, joinCode: "FRI-8M3D",
        startDate: days(3), turns: [fatima.id: 2, "u_maryam": 1, "u_hasan": 3]
    )

    static let noorSwapRequest = SwapRequest(
        id: "s_noor", fromUserId: "u_noor", toUserIds: [fatima.id], kind: .direct,
        message: "My tuition payment moved earlier. Would you like to receive yours later?", fromRound: 4
    )

    static func seedJamiyaExtras(into store: SampleDataStore) {
        store.setSync(summerCircle, at: "\(FirestorePath.jamiyas)/\(summerCircle.id)")
        store.setSync(eidSavings, at: "\(FirestorePath.jamiyas)/\(eidSavings.id)")
        store.setSync(friendsCircle, at: "\(FirestorePath.jamiyas)/\(friendsCircle.id)")
        store.setSync(noorSwapRequest, at: "\(FirestorePath.swapRequests(of: familyCircle.id))/\(noorSwapRequest.id)")
    }
}
