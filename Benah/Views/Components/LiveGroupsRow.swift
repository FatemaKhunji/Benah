// LiveGroupsRow.swift
// "Live groups" circles, shown wherever people are picked. One tap ticks everyone in that Lammah.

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
                    HStack(alignment: .top, spacing: Space.s12) {
                        ForEach(groups) { group in circle(group) }
                    }
                    .padding(.vertical, 4)
                }
                Text("From your Lammahs. Each one is removed a day after it ends.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The group's picture (its initials) over its name; a ring and a tick show it is picked.
    private func circle(_ group: LammahLiveGroup) -> some View {
        let members = group.personIds.filter { !alreadyIn.contains($0) }
        let allPicked = !members.isEmpty && members.allSatisfy(selected.contains)
        return Button {
            onTap(group, members, allPicked)
        } label: {
            VStack(spacing: 6) {
                AvatarView(initials: group.name.initials, size: .large)
                    .overlay {
                        if allPicked { Circle().strokeBorder(Color.benah.brandNavy, lineWidth: 2.5) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if allPicked {
                            BenahIconView(.check, size: 10)
                                .foregroundStyle(Color.benah.textOnBrand)
                                .frame(width: 20, height: 20)
                                .background(Color.benah.brandNavy, in: Circle())
                                .offset(x: 2, y: 2)
                        }
                    }
                Text(group.name)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 72)
        }
        .buttonStyle(.plain)
        .disabled(members.isEmpty)
        .opacity(members.isEmpty ? 0.5 : 1)
        .accessibilityLabel("\(group.name), \(members.count) people")
        .accessibilityAddTraits(allPicked ? .isSelected : [])
    }
}
