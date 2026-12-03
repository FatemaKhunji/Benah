// InvitePeopleView.swift
// Figma: Invite-SavedGroup, Invite-IndividualPeople, InvitationsSent, WaitingHost-HudaInvited
//        (all _FatimaAlrafaei_202406461)
// Task: J3 · Invite & host waiting room
//
// The host picks people from "Your people" or a saved group. Invited people join as
// soon as they accept. People who aren't on Benah yet can't be invited directly:
// share the join code with them instead.
// Note: when the shared people picker (A7) is ready, it can replace the list below.

import SwiftUI

struct InvitePeopleView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Tab { case groups, people }

    @State private var tab: Tab = .people
    @State private var people: [Person] = []
    @State private var groups: [SavedGroup] = []
    @State private var selected: Set<String> = []   // user ids
    @State private var search = ""
    @State private var isSending = false

    private var placesLeft: Int { jamiya.openPlaces }

    private var filtered: [Person] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = query.filter(\.isNumber)
        guard !query.isEmpty else { return people }
        return people.filter {
            $0.name.lowercased().contains(query) || (!digits.isEmpty && ($0.phone ?? "").contains(digits))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text("Invite members")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("You need \(placesLeft) more member\(placesLeft == 1 ? "" : "s"). Directly invited people join as soon as they accept.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)

                    Picker("Invite from", selection: $tab) {
                        Text("Saved groups").tag(Tab.groups)
                        Text("People").tag(Tab.people)
                    }
                    .pickerStyle(.segmented)

                    if tab == .people { peopleList } else { groupList }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle(jamiya.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Text(selectionSummary)
                        .benahFont(.caption)
                        .foregroundStyle(selected.count > placesLeft ? Color.benah.danger : Color.benah.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Send invitations") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(selected.isEmpty || selected.count > placesLeft || isSending)
                    ShareLink(item: "Join my Jam'iya \"\(jamiya.name)\" on Benah with code \(jamiya.joinCode)") {
                        Text("Share code")
                    }
                    .buttonStyle(.benah(.tertiary))
                }
            }
            .task { await load() }
        }
        .toastHost()
    }

    private var selectionSummary: String {
        if selected.count > placesLeft { return "Only \(placesLeft) place\(placesLeft == 1 ? "" : "s") left. Unselect someone." }
        let left = placesLeft - selected.count
        let base = "\(selected.count) selected"
        return left > 0 ? "\(base) · \(left) place\(left == 1 ? "" : "s") left, share your join code to fill \(left == 1 ? "it" : "them")" : base
    }

    // MARK: - People

    private var peopleList: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            BenahTextField(label: "Search your contacts", text: $search, placeholder: "Name or mobile number")
            Text("Your people").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
            if people.isEmpty {
                Text("No people saved yet. Share the join code instead.")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(filtered) { person in
                        personRow(person)
                        if person.id != filtered.last?.id { Divider().padding(.leading, 52) }
                    }
                }
                .benahCard(padding: Space.s12)
            }
        }
    }

    private func personRow(_ person: Person) -> some View {
        let uid = person.userId
        let alreadyIn = uid.map { jamiya.memberIds.contains($0) } ?? false
        let isChecked = uid.map { selected.contains($0) } ?? false
        let detail = alreadyIn ? "Already in this Jam'iya" : (uid == nil ? "Not on Benah · share the code" : (person.detail ?? "Contact"))

        return Button {
            guard let uid, !alreadyIn else { return }
            if isChecked { selected.remove(uid) } else { selected.insert(uid) }
        } label: {
            HStack(spacing: Space.s12) {
                AvatarView(initials: person.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                if uid != nil && !alreadyIn {
                    CheckboxView(isChecked: .constant(isChecked))
                        .allowsHitTesting(false)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .opacity(uid == nil || alreadyIn ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(uid == nil || alreadyIn)
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }

    // MARK: - Saved groups

    private var groupList: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            if groups.isEmpty {
                Text("No saved groups yet.").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
            ForEach(groups) { group in
                let ids = userIds(in: group)
                let isChecked = !ids.isEmpty && ids.allSatisfy { selected.contains($0) }
                Button {
                    if isChecked { ids.forEach { selected.remove($0) } } else { ids.forEach { selected.insert($0) } }
                } label: {
                    HStack(spacing: Space.s12) {
                        BenahIconView(.users, size: 20)
                            .foregroundStyle(Color.benah.brandNavy)
                            .frame(width: 40, height: 40)
                            .background(Color.benah.brandNavyTint, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Text(groupDetail(group)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        CheckboxView(isChecked: .constant(isChecked)).allowsHitTesting(false)
                    }
                    .benahCard(padding: Space.s12)
                }
                .buttonStyle(.plain)
                .disabled(ids.isEmpty)
            }
        }
    }

    private func userIds(in group: SavedGroup) -> [String] {
        group.personIds.compactMap { pid in people.first { $0.id == pid }?.userId }
            .filter { !jamiya.memberIds.contains($0) }
    }

    private func groupDetail(_ group: SavedGroup) -> String {
        let firstNames = group.personIds.compactMap { pid in people.first { $0.id == pid }?.name.split(separator: " ").first }
        let shown = firstNames.prefix(3).joined(separator: ", ")
        let extra = firstNames.count > 3 ? " +\(firstNames.count - 3)" : ""
        return "\(group.personIds.count) people · \(shown)\(extra)"
    }

    // MARK: - Data

    private func load() async {
        guard let myId = session.currentUser?.id else { return }
        people = ((try? await session.store.list(Person.self, in: FirestorePath.people(of: myId))) ?? [])
            .sorted { $0.name < $1.name }
        groups = (try? await session.store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: myId))) ?? []
    }

    private func send() async {
        guard let me = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await JamiyaService(store: session.store, me: me).invite(Array(selected), to: jamiya.id)
            toasts.show("Invitations sent to \(selected.count) \(selected.count == 1 ? "person" : "people")",
                        tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
