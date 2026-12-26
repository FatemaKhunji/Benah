// QattahAddPeople.swift
// The "People" part of the Qattah setup form:
//   • a field "Enter Mobile Number": type a full number and the person is found by it,
//     they don't have to be saved in your contacts
//   • a contacts button at the end of the field that opens your phone contacts
//   • the people already added, each with a remove button
//
// Only people who already have a Benah account can be added.

import SwiftUI

struct QattahAddPeople: View {
    @Bindable var viewModel: QattahSetupViewModel
    var focus: FocusState<QattahSetupForm.Field?>.Binding

    @Environment(AppSession.self) private var session
    @State private var numberText = ""
    @State private var lookup: Lookup = .idle
    @State private var showContacts = false
    @State private var savedGroups: [SavedGroup] = []
    @State private var liveGroups: [LammahLiveGroup] = []
    /// Shared with the contacts sheet, so both mark the same groups.
    @State private var groupPicks = GroupPicks()

    private enum Lookup: Equatable {
        case idle, searching, notOnBenah
        case found(AppUser)
        case itsYou
    }

    private var digits: String { PhoneContacts.normalise(numberText) }
    private var hasFullNumber: Bool { numberText.filter(\.isNumber).count >= 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            numberField
            result
            GroupsRow(saved: savedGroups, live: liveGroups, selected: viewModel.selectedIds,
                      picks: groupPicks, myId: session.userId) { id, _, members, allPicked in
                if allPicked {
                    viewModel.selectedIds.subtract(groupPicks.unpick(id, members: members,
                                                                     selected: viewModel.selectedIds))
                } else {
                    groupPicks.pick(id, members: members)
                    viewModel.selectedIds.formUnion(members)
                    Task { await viewModel.loadNames() }
                }
            }
            addedPeople
        }
        .sheet(isPresented: $showContacts) { contactsSheet }
        .task(id: digits) { await search() }
        .task {
            guard let myId = session.userId else { return }
            let groups = (try? await session.store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: myId))) ?? []
            savedGroups = groups.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            liveGroups = await LammahLiveGroup.load(for: myId, from: session.store)
        }
    }

    // MARK: Number field + contacts button

    private var numberField: some View {
        HStack(spacing: Space.s8) {
            TextField("Enter Mobile Number", text: $numberText)
                .keyboardType(.phonePad)
                .focused(focus, equals: .search)
                .benahFont(.bodyM)
                .accessibilityLabel("Mobile number")
            Button { showContacts = true } label: {
                Image(systemName: "phone.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.benah.qattah)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose from contacts")
        }
        .padding(.leading, Space.s16)
        .padding(.trailing, Space.s4)
        .frame(minHeight: 56)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    // MARK: The person the number belongs to

    @ViewBuilder
    private var result: some View {
        switch lookup {
        case .idle:
            if hasFullNumber { EmptyView() }
        case .searching:
            ProgressView().frame(maxWidth: .infinity)
        case .notOnBenah:
            Text("\(digits) isn't on Benah yet. They need an account first.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        case .itsYou:
            Text("That's your own number. You're always included.")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        case .found(let user):
            HStack(spacing: Space.s12) {
                AvatarView(initials: user.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.fullName).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(digits).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                if viewModel.selectedIds.contains(user.id) {
                    Label("Added", systemImage: "checkmark")
                        .benahFont(.labelM).foregroundStyle(Color.benah.success)
                } else {
                    Button("Add") {
                        viewModel.add(user)
                        numberText = ""
                    }
                    .buttonStyle(.benah(.secondary, size: .small, fullWidth: false))
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: People added so far

    @ViewBuilder
    private var addedPeople: some View {
        if !viewModel.selectedIds.isEmpty {
            VStack(spacing: 0) {
                ForEach(viewModel.participantIds.filter { $0 != viewModel.hostId }, id: \.self) { id in
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: viewModel.name(for: id).initials)
                        Text(viewModel.name(for: id))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Spacer()
                        Button { viewModel.remove(id) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color.benah.textTertiary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(viewModel.name(for: id))")
                    }
                    Divider()
                }
            }
        }
    }

    // MARK: Contacts

    private var contactsSheet: some View {
        NavigationStack {
            ScrollView {
                PeoplePicker(selected: $viewModel.selectedIds, placesLeft: 50, groupPicks: $groupPicks)
                    .padding(.horizontal, Space.s20)
                    .padding(.bottom, Space.s24)
            }
            .benahScreenBackground()
            .navigationTitle("Contacts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showContacts = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Looking the number up

    private func search() async {
        guard hasFullNumber else { lookup = .idle; return }
        if digits == PhoneContacts.normalise(session.currentUser?.phone ?? "") {
            lookup = .itsYou
            return
        }
        lookup = .searching
        let found = await PhoneContacts.benahUsers(withNumbers: [digits], in: session.store)
        guard !Task.isCancelled else { return }
        if let user = found[digits], user.id != session.userId {
            lookup = .found(user)
        } else {
            lookup = .notOnBenah
        }
    }
}
