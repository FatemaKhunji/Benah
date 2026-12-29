// LiveGroupView.swift
// A Live group is everyone in one of my Lammahs. It disappears 3 days after the Lammah unless
// I save it here as a permanent list of my own.

import SwiftUI

struct LiveGroupView: View {
    let group: LammahLiveGroup

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model: YourGroupsViewModel?
    @State private var busy = false

    private var names: MemberNames { MemberNames.shared }

    /// A list name can be shorter than a Lammah name.
    private var listName: String {
        YourGroupsViewModel.cleanName(String(group.name.prefix(YourGroupsViewModel.maxNameLength)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Live group")
                        .benahFont(.overline)
                        .foregroundStyle(Color.benah.success)
                    Text(group.name)
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Removed 3 days after the Lammah, unless you make it a permanent group.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                VStack(spacing: 0) {
                    ForEach(Array(group.personIds.enumerated()), id: \.element) { index, id in
                        HStack(spacing: Space.s12) {
                            AvatarView(initials: names.name(id).initials)
                            Text(names.name(id))
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, Space.s8)
                        .overlay(alignment: .bottom) { if index < group.personIds.count - 1 { Divider() } }
                    }
                }
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    Task { await makePermanent() }
                } label: {
                    if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Make it a permanent group") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(busy || model == nil || model?.isLoading == true)
            }
        }
        .task { await names.load(group.personIds, from: session.store) }
        .task {
            let new = YourGroupsViewModel(session: session)
            model = new
            await new.start()
        }
    }

    private func makePermanent() async {
        guard let model else { return }
        let people = Set(group.personIds)
        let problem = model.isFull ? "You already have \(YourGroupsViewModel.maxLists) lists."
            : people.count > YourGroupsViewModel.maxMembers
                ? "A list can have up to \(YourGroupsViewModel.maxMembers) people."
                : model.membersError(people) ?? model.nameError(listName)
        if let problem {
            toasts.show(problem, tone: .danger, reduceMotion: reduceMotion)
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await model.create(name: listName, memberIds: people)
            toasts.show("\(listName) is now in your lists.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

extension LammahLiveGroup {
    /// The ones not already saved as a permanent list with the same people.
    static func unsaved(_ live: [LammahLiveGroup], saved: [SavedGroup]) -> [LammahLiveGroup] {
        live.filter { group in !saved.contains { Set($0.personIds) == Set(group.personIds) } }
    }
}
