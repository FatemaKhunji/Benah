// GroupsRow.swift
// "My Groups": one row of circles wherever people are picked, holding my saved groups and the
// Live groups (made from my Lammahs, marked with a green dot). One tap ticks everyone in one.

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

struct GroupsRow: View {
    var saved: [SavedGroup] = []
    var live: [LammahLiveGroup] = []
    let selected: Set<String>
    let picks: GroupPicks
    /// Left out of every group (I'm always included already).
    var myId: String? = nil
    /// People who can't be picked again.
    var alreadyIn: [String] = []
    let onTap: (_ id: String, _ name: String, _ members: [String], _ allPicked: Bool) -> Void

    private struct Item: Identifiable {
        let id: String
        let name: String
        let personIds: [String]
        let isLive: Bool
    }

    private var items: [Item] {
        saved.map { Item(id: $0.id, name: $0.name, personIds: $0.personIds, isLive: false) }
            + live.map { Item(id: $0.id, name: $0.name, personIds: $0.personIds, isLive: true) }
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("My Groups")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: Space.s12) {
                        ForEach(items) { item in circle(item) }
                    }
                    .padding(.vertical, 4)
                }
                if !live.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                        Circle().fill(Color.benah.success).frame(width: 8, height: 8)
                        Text("Live group from your Lammah. It's removed 3 days after it ends.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// The group's picture (its initials) over its name; a ring and a tick show it is picked,
    /// and a green dot shows it is a Live group.
    private func circle(_ item: Item) -> some View {
        let members = item.personIds.filter { $0 != myId && !alreadyIn.contains($0) }
        let allPicked = picks.isPicked(item.id, members: members, selected: selected)
        return Button {
            onTap(item.id, item.name, members, allPicked)
        } label: {
            VStack(spacing: 6) {
                AvatarView(initials: item.name.initials, size: .large)
                    .overlay {
                        if allPicked { Circle().strokeBorder(Color.benah.brandNavy, lineWidth: 2.5) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if item.isLive {
                            Circle()
                                .fill(Color.benah.success)
                                .frame(width: 14, height: 14)
                                .overlay { Circle().strokeBorder(Color.benah.bgSurface, lineWidth: 2) }
                        }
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
                Text(item.name)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .nameUnderPicture()
            }
            .frame(width: 72)
        }
        .buttonStyle(.plain)
        .disabled(members.isEmpty)
        .opacity(members.isEmpty ? 0.5 : 1)
        .accessibilityLabel("\(item.name), \(item.isLive ? "live group, " : "")\(members.count) people")
        .accessibilityHint(allPicked ? "Untick everyone in this group" : "Tick everyone in this group")
        .accessibilityAddTraits(allPicked ? .isSelected : [])
    }
}
