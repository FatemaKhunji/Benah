// SampleData+Lammah.swift
// The Lammahs from the Figma prototype (section 04), so every Lammah screen can be
// tried without Firebase. Dates are the ones in the designs (November/December 2026).
//
//   Family Winter Camp     you organise · people first · date vote open
//   Neighbours' dinner     you organise · no time works for everyone (needs a decision)
//   Cousins' farm night    you organise · place first · date vote open (ends in a tie)
//   Huda's graduation dinner   invitation from Huda · pick your days
//   Padel & karak night    Huda organises · confirmed · you're a guest
//   Eid brunch             completed

import Foundation

extension SampleData {
    private static func slot(_ day: DayKey, _ parts: [DayPart] = []) -> DaySlot { DaySlot(day: day, parts: parts) }

    private static func at(_ day: DayKey, hour: Int) -> Date {
        LammahDay.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: LammahDay.date(day)) ?? .now
    }

    private static let ahmedFamily = "From Ahmed family"

    // MARK: Family Winter Camp (people first, voting on the date)

    static var winterCamp: Lammah {
        let people = [fatima.id, "u_maryam", "u_hasan", "u_zainab", "u_ahmed", "u_noor", "u_ali", "u_huda"]
        var l = Lammah(id: "l_winter", title: "Family Winter Camp",
                       details: "A relaxed evening at a winter camp with the whole family.",
                       hostId: fatima.id, participantIds: people, approach: .dateFirst, joinCode: "LMH-W1NT")
        for id in people { l.memberStatus[id] = .joined }
        for id in ["u_maryam", "u_hasan", "u_zainab", "u_ahmed", "u_noor", "u_ali"] { l.memberSource[id] = ahmedFamily }
        l.memberSource["u_huda"] = "Contact · just added"
        l.memberSource[fatima.id] = "Organiser"

        let days = ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11",
                    "2026-12-12", "2026-12-13", "2026-12-16"]
        l.candidateDays = days.map { slot($0) }
        for id in people {
            l.availability[id] = [slot("2026-12-11", [.maghrib, .isha]),
                                  slot("2026-12-13", [.asr, .maghrib]),
                                  slot("2026-12-16", [.isha])]
        }
        l.availability[fatima.id] = [slot("2026-12-11", [.maghrib, .isha]), slot("2026-12-12"),
                                     slot("2026-12-13", [.asr, .maghrib, .isha]), slot("2026-12-16", [.isha])]
        l.dateOptions = l.fullMatches(in: l.computeOptions())
        l.stage = .dateVote
        l.voteClosesAt = LammahDay.calendar.date(byAdding: .day, value: 2, to: .now)
        let fri = l.dateOptions.first { $0.day == "2026-12-11" }?.id ?? ""
        let sun = l.dateOptions.first { $0.day == "2026-12-13" }?.id ?? ""
        let wed = l.dateOptions.first { $0.day == "2026-12-16" }?.id ?? ""
        l.dateVotes = ["u_maryam": fri, "u_hasan": fri, "u_zainab": fri, "u_ahmed": fri, "u_noor": sun, "u_ali": wed]

        // The places Fatima is considering (Venue-HostAddsPlaces).
        l.venues = [
            Venue(id: "v_rawda", name: "Al Rawda Winter Camp", mapLink: "maps.app.goo.gl/alrawda-camp",
                  suggestedBy: fatima.id,
                  costs: LammahCosts(label: "Camp rental", venuePrice: Money(dinars: 180), deposit: Money(dinars: 60),
                                     depositDeadline: at("2026-12-01", hour: 12), insurance: Money(dinars: 80),
                                     split: .weighted, childWeight: 0.5),
                  addedAt: at("2026-11-01", hour: 10)),
            Venue(id: "v_jaw", name: "Jaw Beach Camp", mapLink: "maps.app.goo.gl/jaw-beach-camp",
                  suggestedBy: fatima.id,
                  costs: LammahCosts(label: "Camp rental", venuePrice: Money(dinars: 140), split: .equal),
                  addedAt: at("2026-11-01", hour: 11)),
            Venue(id: "v_majlis", name: "Family majlis", mapLink: "maps.app.goo.gl/fatima-majlis",
                  note: "Fatima's home, so there's nothing to pay", suggestedBy: fatima.id,
                  addedAt: at("2026-11-01", hour: 12)),
        ]
        // Everyone else has already said who is coming (used on the final check).
        for id in people where id != fatima.id { l.attendance[id] = Attendance(going: true, children: 0) }
        l.attendance["u_maryam"] = Attendance(going: true, children: 1)
        l.attendance["u_zainab"] = Attendance(going: true, children: 1)
        l.createdAt = at("2026-11-01", hour: 9)
        return l
    }

    // MARK: Neighbours' dinner (no time works for everyone)

    static var neighboursDinner: Lammah {
        let people = [fatima.id, "u_maryam", "u_hasan", "u_zainab", "u_sara", "u_noor", "u_ali", "u_huda"]
        var l = Lammah(id: "l_neighbours", title: "Neighbours' dinner", hostId: fatima.id,
                       participantIds: people, approach: .dateFirst, joinCode: "LMH-N8BR")
        for id in people { l.memberStatus[id] = .joined }
        l.memberSource[fatima.id] = "Organiser"
        let home = Venue(id: "v_home", name: "Your home", note: "Fatima's home, so there's nothing to pay",
                         suggestedBy: fatima.id)
        l.venues = [home]
        l.confirmedVenueId = home.id
        l.candidateDays = [slot("2026-11-22"), slot("2026-11-28")]
        for id in people {
            var slots: [DaySlot] = []
            if !["u_ali", "u_noor"].contains(id) { slots.append(slot("2026-11-28", [.isha])) }
            if !["u_huda", "u_sara"].contains(id) { slots.append(slot("2026-11-22", [.maghrib])) }
            l.availability[id] = slots
        }
        l.dateOptions = l.computeOptions()
        l.stage = .needsDecision
        for id in people where id != fatima.id { l.attendance[id] = Attendance(going: true, children: 0) }
        l.attendance["u_maryam"] = Attendance(going: true, children: 1)
        l.attendance["u_zainab"] = Attendance(going: true, children: 1)
        l.createdAt = at("2026-10-30", hour: 9)
        return l
    }

    // MARK: Cousins' farm night (place first, date vote)

    static var cousinsFarmNight: Lammah {
        let people = [fatima.id, "u_maryam", "u_hasan", "u_zainab", "u_ahmed", "u_noor", "u_ali", "u_huda"]
        var l = Lammah(id: "l_cousins", title: "Cousins' farm night",
                       details: "A night at Grandpa's farm with all the cousins.",
                       hostId: fatima.id, participantIds: people, approach: .placeFirst, joinCode: "LMH-F4RM")
        for id in people { l.memberStatus[id] = .joined }
        for id in ["u_maryam", "u_hasan", "u_zainab", "u_ahmed", "u_noor", "u_ali"] { l.memberSource[id] = ahmedFamily }
        l.memberSource[fatima.id] = "Organiser"
        let farm = Venue(id: "v_farm", name: "Grandpa's farm", mapLink: "maps.app.goo.gl/grandpas-farm",
                         note: "Family farm, so there's nothing to pay", suggestedBy: fatima.id)
        l.venues = [farm]
        l.confirmedVenueId = farm.id
        let fri4 = slot("2026-12-04", [.maghrib, .isha])
        let fri11 = slot("2026-12-11", [.maghrib, .isha])
        let sat12 = slot("2026-12-12")
        l.candidateDays = [fri4, fri11, sat12]
        // 7 can come on Fri 11, 6 on Fri 4, 5 on Sat 12 (as in PlaceFirst-DateVote).
        for (index, id) in people.enumerated() {
            var slots: [DaySlot] = []
            if index != 7 { slots.append(fri11) }
            if index < 6 { slots.append(fri4) }
            if index < 5 { slots.append(sat12) }
            l.availability[id] = slots
        }
        l.startDateVote(with: l.computeOptions())
        let a = l.dateOptions.first { $0.day == "2026-12-11" }?.id ?? ""
        let b = l.dateOptions.first { $0.day == "2026-12-04" }?.id ?? ""
        l.dateVotes = ["u_maryam": a, "u_hasan": a, "u_zainab": a, "u_ahmed": b, "u_noor": b, "u_ali": b, "u_huda": b]
        for id in people where id != fatima.id { l.attendance[id] = Attendance(going: true, children: 0) }
        l.attendance["u_maryam"] = Attendance(going: true, children: 1)
        l.attendance["u_zainab"] = Attendance(going: true, children: 1)
        l.createdAt = at("2026-11-02", hour: 9)
        return l
    }

    // MARK: Huda's graduation dinner (invitation)

    static var hudasDinner: Lammah {
        let people = ["u_huda", "u_sara", "u_maryam", "u_hasan", "u_zainab", fatima.id, "u_ali", "u_noor"]
        var l = Lammah(id: "l_huda", title: "Huda's graduation dinner", hostId: "u_huda",
                       participantIds: people, approach: .dateFirst, joinCode: "LMH-5T2C")
        for id in people { l.memberStatus[id] = .joined }
        l.memberStatus[fatima.id] = .invited
        l.memberSource[fatima.id] = "Invited by Huda"
        l.candidateDays = ["2026-12-13", "2026-12-14", "2026-12-15", "2026-12-16",
                           "2026-12-17", "2026-12-18", "2026-12-19"].map { slot($0) }
        l.availability["u_huda"] = [slot("2026-12-14"), slot("2026-12-16", [.isha]), slot("2026-12-17")]
        l.availability["u_sara"] = [slot("2026-12-14"), slot("2026-12-16", [.maghrib, .isha])]
        l.availability["u_maryam"] = [slot("2026-12-16"), slot("2026-12-17")]
        l.availability["u_hasan"] = [slot("2026-12-14", [.isha]), slot("2026-12-16", [.isha])]
        l.createdAt = at("2026-11-05", hour: 9)
        return l
    }

    // MARK: Padel & karak night (confirmed, Fatima is a guest)

    static var padelKarak: Lammah {
        let people = ["u_huda", fatima.id, "u_ahmed", "u_omar", "u_ali", "u_noor", "u_sara", "u_maryam"]
        var l = Lammah(id: "l_padel", title: "Padel & karak night", hostId: "u_huda",
                       participantIds: people, approach: .placeFirst, joinCode: "LMH-P4DL")
        for id in people { l.memberStatus[id] = .joined }
        let club = Venue(id: "v_padel", name: "Riffa Padel Club", mapLink: "maps.app.goo.gl/riffa-padel",
                         suggestedBy: "u_huda",
                         costs: LammahCosts(label: "Court booking", venuePrice: Money(dinars: 24), split: .equal))
        l.venues = [club]
        l.confirmedVenueId = club.id
        let option = DateOption(day: "2026-11-19", parts: [.isha], availableIds: Array(people.prefix(6)),
                                unavailableIds: ["u_sara", "u_maryam"])
        l.candidateDays = [option.slot]
        l.confirmedOption = option
        for id in people { l.attendance[id] = Attendance(going: !["u_sara", "u_maryam"].contains(id), children: 0) }
        l.linkedQattahId = padelNight.id
        l.stage = .confirmed
        l.createdAt = at("2026-10-20", hour: 9)
        return l
    }

    // MARK: Eid brunch (completed)

    static var eidBrunch: Lammah {
        let people = ["u_maryam", fatima.id, "u_ahmed", "u_ali", "u_hasan", "u_huda", "u_noor", "u_zainab", "u_sara", "u_omar"]
        var l = Lammah(id: "l_eid", title: "Eid brunch", hostId: "u_maryam",
                       participantIds: people, approach: .dateFirst, joinCode: "LMH-E1DB")
        for id in people { l.memberStatus[id] = .joined }
        let majlis = Venue(id: "v_eid", name: "Family majlis, Riffa", suggestedBy: "u_maryam",
                           costs: LammahCosts(label: "Brunch catering", venuePrice: Money(dinars: 66), split: .equal))
        l.venues = [majlis]
        l.confirmedVenueId = majlis.id
        l.confirmedOption = DateOption(day: "2026-03-28", parts: [.dhuhr], availableIds: people)
        for id in people { l.attendance[id] = Attendance(going: id != "u_omar", children: 0) }
        l.attendance[fatima.id] = Attendance(going: true, children: 1)
        l.attendance["u_zainab"] = Attendance(going: true, children: 1)
        l.everyonePaid = true
        l.stage = .completed
        l.createdAt = at("2026-03-01", hour: 9)
        return l
    }

    static var lammahs: [Lammah] {
        [winterCamp, neighboursDinner, cousinsFarmNight, hudasDinner, padelKarak, eidBrunch]
    }
}
