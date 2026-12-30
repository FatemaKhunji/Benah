// QattahPeopleSheet.swift
// Everyone in a Qattah: opens when the circles on its home card are tapped.
// Names only; who paid is on the Qattah's own page.

import SwiftUI

struct QattahPeopleSheet: View {
    let qattah: Qattah

    @Environment(AppSession.self) private var session
    /// Tried once: a deleted account has no name, and shows as "Member".
    @State private var namesLoaded = false
    private var names: MemberNames { MemberNames.shared }

    /// The host first, then the others in their order, and last those who haven't accepted.
    private var people: [String] {
        let all = qattah.peopleCounted + qattah.invitedIds
        return all.filter { $0 == qattah.hostId } + all.filter { $0 != qattah.hostId }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(people.count == 1 ? "1 participant" : "\(people.count) participants")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(qattah.title)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .padding(.top, Space.s4)
                    .padding(.bottom, Space.s8)
                ForEach(people, id: \.self) { id in
                    if names.names[id] == nil, !namesLoaded {
                        QattahPersonSkeleton().padding(.vertical, Space.s12)
                    } else {
                        personRow(id)
                    }
                    if id != people.last { Divider() }
                }
            }
            .padding(Space.s20)
            .padding(.top, Space.s8)
        }
        .background(Color.benah.bgSurface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            await names.load(people, from: session.store)
            namesLoaded = true
        }
    }

    private func personRow(_ id: String) -> some View {
        HStack(spacing: Space.s12) {
            AvatarView(initials: names.names[id]?.initials ?? "")
            VStack(alignment: .leading, spacing: 2) {
                Text(names.display(id, me: session.userId))
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if id == qattah.hostId {
                    Text("Host")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer()
        }
        .padding(.vertical, Space.s12)
        .accessibilityElement(children: .combine)
    }
}
