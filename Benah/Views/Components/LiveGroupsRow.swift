// LiveGroupsRow.swift
// "Live groups" circles, shown wherever people are picked. One tap ticks everyone in that Lammah.

import SwiftUI

/// Which groups the person actually tapped. A group is marked only if it was tapped: another
/// group whose members happen to be ticked as a result stays unmarked.
struct GroupPicks: Equatable, Sendable {
    private var tapped: [String: Set<String>] = [:]

    /// Tapped, and everyone in it is still ticked (removing one person unmarks it).
    func isPicked(_ id: String, members: [String], selected: Set<String>) -> Bool {
        tapped[id] != nil && !members.isEmpty && members.allSatisfy(selected.contains)
    }

    mutating func pick(_ id: String, members: [String]) {
        tapped[id] = Set(members)
    }

    /// Untaps a group and returns who to untick: its members, except those another
    /// marked group still includes.
    mutating func unpick(_ id: String, members: [String], selected: Set<String>) -> Set<String> {
        tapped[id] = nil
        let kept = tapped.values.filter { $0.isSubset(of: selected) }.reduce(into: Set<String>()) { $0.formUnion($1) }
        return Set(members).subtracting(kept)
    }
}

struct LiveGroupsRow: View {
    let groups: [LammahLiveGroup]
    let selected: Set<String>
    let picks: GroupPicks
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
        let allPicked = picks.isPicked(group.id, members: members, selected: selected)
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
