// LiveGroupsRow.swift
// "Live groups" chips, shown wherever people are picked. One tap ticks everyone in that Lammah.

import SwiftUI

struct LiveGroupsRow: View {
    let groups: [LammahLiveGroup]
    let selected: Set<String>
    /// People who can't be picked again.
    var alreadyIn: [String] = []
    let onTap: (_ group: LammahLiveGroup, _ members: [String], _ allPicked: Bool) -> Void

    var body: some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Live groups")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s8) {
                        ForEach(groups) { group in chip(group) }
                    }
                }
                Text("From your Lammahs. Each one is removed a day after it ends.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    private func chip(_ group: LammahLiveGroup) -> some View {
        let members = group.personIds.filter { !alreadyIn.contains($0) }
        let allPicked = !members.isEmpty && members.allSatisfy(selected.contains)
        return Button {
            onTap(group, members, allPicked)
        } label: {
            HStack(spacing: 6) {
                BenahIconView(allPicked ? .check : .users, size: 14)
                Text("\(group.name) · \(members.count)").benahFont(.labelM)
            }
            .foregroundStyle(allPicked ? Color.benah.textOnBrand : Color.benah.brandNavy)
            .padding(.horizontal, Space.s12)
            .frame(height: 36)
            .background(allPicked ? Color.benah.brandNavy : Color.benah.brandNavyTint, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(members.isEmpty)
        .accessibilityLabel("\(group.name), \(members.count) people")
        .accessibilityAddTraits(allPicked ? .isSelected : [])
    }
}
