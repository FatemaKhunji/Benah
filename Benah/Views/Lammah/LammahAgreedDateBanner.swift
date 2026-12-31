// LammahAgreedDateBanner.swift
// Task: L4 · The day of the Lammah
//
// Tells everyone which day was selected, however it was chosen.

import SwiftUI

struct LammahAgreedDateBanner: View {
    let lammah: Lammah

    var body: some View {
        if let day = lammah.confirmedDate {
            LammahPlanBanner(
                title: "\(lammah.confirmedWhenText ?? day.lammahShortDay) is selected",
                message: message,
                tone: .success)
        }
    }

    private var message: String {
        guard lammah.dateAgreedWithoutVote else { return "This is the day of the Lammah." }
        let free = lammah.confirmedDate.map(lammah.availableMembers(on:)) ?? []
        return Set(lammah.memberIds).isSubset(of: free)
            ? "Everyone agreed on this date, so no vote is needed."
            : "Everyone who shared days is free, so no vote is needed."
    }
}
