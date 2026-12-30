// QattahAddPeople.swift
// The "People" part of the Qattah setup form:
//   • a field for a name or a mobile number. A name shows the contacts that fit above the
//     keyboard (ContactSuggestionsBar); tapping one fills in the number. A full number finds
//     the person, who doesn't have to be saved in your contacts
//   • a contacts button at the end of the field that opens your phone contacts
//   • the people already added, each with a remove button
//
// Only people who already have a Benah account can be added.

import SwiftUI

struct QattahAddPeople: View {
    @Bindable var viewModel: QattahSetupViewModel
    /// Kept by the sheet, which also shows its suggestions (`.contactSuggestions`).
    @Bindable var search: ContactSearch

    @Environment(AppSession.self) private var session
    @Environment(\.openURL) private var openURL
    @FocusState private var isTyping: Bool
    @State private var lookup: Lookup = .idle
    @State private var showContacts = false
    @State private var savedGroups: [SavedGroup] = []
    @State private var liveGroups: [LammahLiveGroup] = []
    /// Shared with the contacts sheet, so both mark the same groups.
    @State private var groupPicks = GroupPicks()

    private enum Lookup: Equatable {
        case idle, searching, notOnBenah, failed
        case found(AppUser)
        case itsYou
    }

    private var digits: String { NumberEntry.localDigits(search.text) }
    private var hasFullNumber: Bool { NumberEntry.isFullNumber(search.text) }
    private var isName: Bool { NumberEntry.isName(search.text) }

    /// What's wrong with the number. An unfinished one is only wrong once the typing stopped.
    private var problem: String? {
        if search.text.isEmpty { return nil }
        if isName { return isTyping ? nil : "Choose a contact, or type their mobile number." }
        guard hasFullNumber else { return isTyping ? nil : PhoneFormat.invalidMessage }
        switch lookup {
        case .notOnBenah: return "\(digits) isn't on Benah yet. They need an account first."
        case .itsYou: return "That's your own number. You're always included."
        case .failed: return "Couldn't check this number. Check your connection and try again."
        case .found(let user) where viewModel.selectedIds.contains(user.id): return "\(user.fullName) is already added."
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 6) {
                numberField
                QattahFieldError(text: problem)
                contactsNote
            }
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
        .task(id: digits) { await lookUp() }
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
            TextField("Name or mobile number", text: $search.text)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                // Letters and digits. Not .phonePad: that one floats on iPad.
                .keyboardType(UIDevice.current.userInterfaceIdiom == .pad ? .default : .namePhonePad)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .frame(minHeight: 44)
                .onChange(of: search.text) { _, typed in
                    let clean = NumberEntry.clean(typed)
                    if clean != typed { search.text = clean }
                    Task { await search.loadIfNeeded() }
                }
                .onChange(of: isTyping) { _, now in search.isTyping = now }
                // A contact was tapped: its number is in, so "Add" must be visible.
                .onChange(of: search.picks) { isTyping = false }
                .onDisappear { search.isTyping = false }
                .accessibilityHint(problem ?? "")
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
        .qattahErrorBorder(problem != nil)
    }

    /// A name was typed, but there is nothing to suggest. The number can always be typed.
    @ViewBuilder
    private var contactsNote: some View {
        if isName, isTyping {
            if search.access == .denied {
                HStack(spacing: Space.s8) {
                    Text("Contacts are off. Type the full number.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                    Button("Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                }
            } else if search.isReady, search.suggestions.isEmpty {
                Text(search.access == .limited ? "None of the contacts you shared fits. Type the number instead."
                                               : "No contact fits. Type the number instead.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    // MARK: The person the number belongs to

    @ViewBuilder
    private var result: some View {
        switch lookup {
        case .idle, .notOnBenah, .itsYou, .failed:
            EmptyView() // said under the field
        case .searching:
            QattahPersonSkeleton()
        case .found(let user) where viewModel.selectedIds.contains(user.id):
            EmptyView()
        case .found(let user):
            HStack(spacing: Space.s12) {
                AvatarView(initials: user.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.fullName).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(digits).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                Button("Add") {
                    lookup = .idle
                    search.text = ""
                    viewModel.add(user)
                }
                .buttonStyle(.benah(.secondary, size: .small, fullWidth: false))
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
                PeoplePicker(selected: $viewModel.selectedIds, placesLeft: Qattah.maximumPeople - 1, groupPicks: $groupPicks)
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

    private func lookUp() async {
        guard hasFullNumber else { lookup = .idle; return }
        if digits == PhoneContacts.normalise(session.currentUser?.phone ?? "") {
            lookup = .itsYou
            return
        }
        lookup = .searching
        let found = await PhoneContacts.lookUp(digits, in: session.store)
        guard !Task.isCancelled else { return }
        switch found {
        case .found(let user): lookup = user.id == session.userId ? .itsYou : .found(user)
        case .notOnBenah: lookup = .notOnBenah
        case .failed: lookup = .failed
        }
    }
}
