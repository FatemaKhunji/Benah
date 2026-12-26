// LammahAgreedDateBanner.swift
// Task: L4 · One day suits everyone
//
// Tells everyone that the date was selected without a vote.

import SwiftUI

struct LammahAgreedDateBanner: View {
    let lammah: Lammah

    var body: some View {
        if lammah.dateAgreedWithoutVote, let day = lammah.confirmedDate {
            LammahPlanBanner(
                title: "\(day.lammahShortDay) is selected",
                message: lammah.unavailable.isEmpty
                    ? "Everyone agreed on this date, so no vote is needed."
                    : "Everyone who shared days is free, so no vote is needed.",
                tone: .success)
        }
    }
}
