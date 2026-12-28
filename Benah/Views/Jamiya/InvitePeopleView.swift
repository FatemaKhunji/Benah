// InvitePeopleView.swift
// Figma: Invite-SavedGroup, Invite-IndividualPeople, InvitationsSent, WaitingHost-HudaInvited
//        (all _FatimaAlrafaei_202406461)
// Task: J3 · Invite & host waiting room
//
// `PeoplePicker` searches the phone's contacts like WhatsApp (type a name or number, see the
// matches): those already on Benah can be ticked and get an in-app invitation; the others
// get the join code by message. It's used in two places:
//   • step 3 of creating a Jam'iya (people are invited the moment it's created)
//   • the waiting room's "Invite people" sheet (`InvitePeopleView`)
// Invited people join as soon as they accept. People who aren't on Benah yet can't be
// invited directly: share the join code with them instead.
// No separate friends list: the phone's contacts are the list (team decision, Dec 2026).

import SwiftUI
import UIKit
import Contacts
import ContactsUI
import MessageUI

// MARK: - Picker (shared)

struct PeoplePicker: View {
    /// Selected Benah user ids.
    @Binding var selected: Set<String>
    /// People already in the Jam'iya (shown, not selectable).
    var alreadyIn: [String] = []
    /// How many more people fit.
    let placesLeft: Int
    /// Message to send people who aren't on Benah. nil = the Jam'iya doesn't exist yet.
    var shareText: String? = nil
    /// Show "You" first in the row of picked faces (when creating).
    var showsMe: Bool = false
    /// Show the person's saved groups (Your groups, task H5) as chips: one tap ticks
    /// everyone in the group. Off inside the group editor itself.
    var showsSavedGroups: Bool = true
    /// Jam'iya: long names wrap instead of being cut. Off for the other features.
    var fullNames: Bool = false
    /// How saved groups look: small chips (Jam'iya, Qattah) or a "My Groups" row of
    /// circles with the group's initials (Lammah).
    var groupsStyle: GroupsStyle = .chips
    enum GroupsStyle { case chips, circles }
    /// Set in the waiting room: each Benah row gets its own Invite button that sends at once
    /// (no ticking, no Send button). Returns true when the invitation went out.
    var inviteNow: ((String) async -> Bool)? = nil

    @Environment(AppSession.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var access: PhoneContacts.Access = PhoneContacts.access
    /// Bumped when the shared contacts change, so the list loads again without a restart.
    @State private var reloadToken = 0
    @State private var showAccessPicker = false
    @State private var contacts: [PhoneContact] = []
    @State private var usersByPhone: [String: AppUser] = [:]
    /// Typed numbers whose search ended without finding anyone. Not in here: still searching.
    @State private var lookups: [String: PhoneContacts.Lookup] = [:]
    /// Bumped by "Try again".
    @State private var lookupAttempt = 0
    @State private var isLoading = false
    @State private var search = ""
    @State private var savedGroups: [SavedGroup] = []
    /// A list with more people than places left: the sheet that asks which ones.
    @State private var listChoice: ListChoice?
    /// A contact not on Benah being invited by text message.
    @State private var smsInvite: SMSInvite?
    /// Invited from this sheet (inviteNow), and the one being sent.
    @State private var invitedHere: Set<String> = []
    @State private var sendingTo: String?

    private var myId: String? { session.currentUser?.id }

    private var filtered: [PhoneContact] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = query.filter(\.isNumber)
        let matches = query.isEmpty ? contacts : contacts.filter {
            $0.name.lowercased().contains(query) || (!digits.isEmpty && $0.phone.contains(digits))
        }
        // Each person once (a card with three numbers isn't listed three times).
        return PhoneContacts.displayRows(matches) { phone in user(forPhone: phone)?.id }
    }

    private func user(forPhone phone: String) -> AppUser? {
        guard let user = usersByPhone[phone], user.id != myId else { return nil }
        return user
    }

    private var onBenah: [PhoneContact] { filtered.filter { user(for: $0) != nil } }
    private var notOnBenah: [PhoneContact] { filtered.filter { user(for: $0) == nil } }

    private func user(for contact: PhoneContact) -> AppUser? {
        guard let user = usersByPhone[contact.phone], user.id != myId else { return nil }
        return user
    }

    var body: some View {
        contactList
            .task { await loadSavedGroups() }
            .sheet(item: $listChoice) { choice in
                ListMemberChooser(choice: choice) { chosen in
                    withAnimation(.snappy) {
                        selected.subtract(choice.members)
                        selected.formUnion(chosen)
                    }
                }
            }
            .task(id: "\(access)-\(reloadToken)") {
                if access == .allowed || access == .limited { await load() } else { contacts = [] }
            }
            // Contacts shared or changed (the "add more" picker, or Settings): reload right away.
            .onReceive(NotificationCenter.default.publisher(for: .CNContactStoreDidChange)) { _ in
                refreshAccess(reload: true)
            }
            // Back from Settings: the permission may have changed.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshAccess(reload: false) }
            }
            // Native iOS picker to share more contacts (limited access).
            .contactAccessPicker(isPresented: $showAccessPicker) { _ in refreshAccess(reload: true) }
            .sheet(item: $smsInvite) { invite in
                if MFMessageComposeViewController.canSendText() {
                    MessageComposer(recipient: invite.phone, body: invite.body) { smsInvite = nil }
                        .ignoresSafeArea()
                } else {
                    // No Messages (e.g. the Simulator): the share sheet instead.
                    ActivityShareSheet(text: invite.body).presentationDetents([.medium, .large])
                }
            }
    }

    private func refreshAccess(reload: Bool) {
        let now = PhoneContacts.access
        if now != access { access = now } else if reload { reloadToken += 1 }
    }

    // MARK: Permission (one quiet line under the search bar, not a card)

    @ViewBuilder
    private var accessNote: some View {
        switch access {
        case .allowed:
            EmptyView()
        case .notAsked:
            note("Find people from your contacts.", action: "Allow") {
                Task { access = await PhoneContacts.requestAccessIfNeeded() }
            }
        case .limited:
            HStack(spacing: Space.s12) {
                Text("You're sharing some contacts.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                Spacer(minLength: Space.s8)
                Button { showAccessPicker = true } label: {
                    Text("Add more").benahFont(.labelM).foregroundStyle(Color.benah.brandNavy).largeTapArea()
                }
                Button { openSettings() } label: {
                    Text("Settings").benahFont(.labelM).foregroundStyle(Color.benah.brandNavy).largeTapArea()
                }
                    .accessibilityLabel("Manage shared contacts or allow all in Settings")
            }
        case .denied:
            note(shareText == nil
                 ? "Contacts are off. Type a full number, or share the join code after creating."
                 : "Contacts are off. Type a full number, or share the join code.",
                 action: "Settings") { openSettings() }
        }
    }

    private func note(_ text: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: Space.s12) {
            Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s8)
            Button(action, action: perform)
                .benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    // MARK: List

    /// WhatsApp-style: picked faces on top, a search bar, and matches only once you type.
    private var contactList: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            if showsMe || !selected.isEmpty { pickedFaces }
            if showsSavedGroups && inviteNow == nil && !savedGroups.isEmpty {
                switch groupsStyle {
                case .chips: groupChips
                case .circles: groupCircles
                }
            }
            searchBar
            accessNote
            if isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if filtered.isEmpty {
                // Nothing typed and no contacts yet: show nothing (not 'No contacts match ""').
                if !search.isEmpty { numberResult }
            } else {
                // A full mobile number that isn't one of the matching contacts: offer it too,
                // so anyone on Benah can be added by number without saving them first.
                if typedNumberIsNew { numberResult }
                alphabetical(filtered)
            }
            // Limited access: iOS's own button lists matching contacts that aren't shared
            // yet; tapping one shares it with Benah and it appears above.
            if access == .limited, !search.trimmingCharacters(in: .whitespaces).isEmpty {
                ContactAccessButton(queryString: search) { _ in refreshAccess(reload: true) }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: Space.s8) {
            BenahIconView(.search, size: 16).foregroundStyle(Color.benah.textTertiary)
            TextField("Search a name or type a mobile number", text: $search)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                .autocorrectionDisabled()
                .accessibilityLabel("Search contacts")
            if !search.isEmpty {
                Button { search = "" } label: {
                    BenahIconView(.close, size: 14).foregroundStyle(Color.benah.textTertiary).largeTapArea()
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Space.s12)
        .frame(height: 44)
        .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// True when the search is a full 8-digit number that none of the listed contacts has.
    private var typedNumberIsNew: Bool {
        let digits = PhoneContacts.normalise(search)
        return digits.count == 8 && search.filter(\.isNumber).count >= 8
            && !filtered.contains { $0.phone == digits }
    }

    /// A full number that isn't saved in the phone can still find a Benah user.
    @ViewBuilder
    private var numberResult: some View {
        let digits = PhoneContacts.normalise(search)
        Group {
            if digits.count == 8, let user = usersByPhone[digits], user.id != myId {
                rows([PhoneContact(id: "number-\(digits)", name: user.fullName, phone: digits)])
            } else if digits.count == 8, usersByPhone[digits] == nil, lookups[digits] == nil {
                Text("Searching…")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            } else if digits.count == 8, lookups[digits] == .failed {
                note("Couldn't search. Check your connection.", action: "Try again") {
                    lookups[digits] = nil
                    lookupAttempt += 1
                }
            } else if digits.count == 8 {
                Text("\(digits) isn't on Benah yet. Share the join code with them.")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            } else {
                Text("No contacts match \"\(search)\".")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            }
        }
        // A typed number that isn't in the contacts: look it up on its own.
        .task(id: "\(digits)-\(lookupAttempt)") {
            let digits = digits // the number may change while this one is searched
            guard digits.count == 8, usersByPhone[digits] == nil else { return }
            lookups[digits] = nil
            // Saved under its own number, so an older search never answers for a newer one.
            switch await PhoneContacts.lookUp(digits, in: session.store) {
            case .found(let user): usersByPhone[digits] = user
            case let other: lookups[digits] = other
            }
        }
    }

    /// Picked people as round faces (tap one to remove it), "You" first when creating.
    private var pickedFaces: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Space.s12) {
                if showsMe {
                    face(initials: session.currentUser?.initials ?? "?", name: "You", isMe: true)
                }
                ForEach(Array(selected).sorted(), id: \.self) { uid in
                    let user = usersByPhone.values.first { $0.id == uid }
                    // Someone added from a saved group may not be in this phone's contacts.
                    let fullName = user?.fullName ?? MemberNames.shared.name(uid)
                    Button { withAnimation(.snappy) { _ = selected.remove(uid) } } label: {
                        face(initials: fullName.initials,
                             name: user?.firstName ?? MemberNames.shared.firstName(uid), isMe: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(user?.firstName ?? "member")")
                }
            }
            .padding(.top, 4)
        }
    }

    private func face(initials: String, name: String, isMe: Bool) -> some View {
        VStack(spacing: 4) {
            AvatarView(initials: initials)
                .overlay(alignment: .topTrailing) {
                    if !isMe {
                        BenahIconView(.close, size: 8)
                            .foregroundStyle(Color.benah.bgSurface)
                            .frame(width: 16, height: 16)
                            .background(Color.benah.textSecondary, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
            Text(name).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                .lineLimit(fullNames ? nil : 1)
                .multilineTextAlignment(.center)
        }
        .frame(width: fullNames ? 80 : 52)
    }

    /// All contacts A–Z under letter headings, like the Phone app; typing filters them.
    private func alphabetical(_ items: [PhoneContact]) -> some View {
        let groups = Dictionary(grouping: items) { contact -> String in
            let first = contact.name.first.map { String($0).uppercased() } ?? "#"
            return first.first?.isLetter == true ? first : "#"
        }
        let letters = groups.keys.sorted { a, b in a == "#" ? false : (b == "#" ? true : a < b) }
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(letter)
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textTertiary)
                    .padding(.top, Space.s12)
                    .padding(.bottom, Space.s4)
                    .accessibilityAddTraits(.isHeader)
                rows(groups[letter] ?? [])
            }
        }
    }

    private func rows(_ items: [PhoneContact]) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { contact in
                row(contact)
                Divider().padding(.leading, 52)
            }
        }
    }

    private func roundTick(_ isOn: Bool) -> some View {
        ZStack {
            if isOn {
                Circle().fill(Color.benah.jamiyaSolid)
                BenahIconView(.check, size: 12).foregroundStyle(Color.benah.textOnBrand)
            } else {
                Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
    }

    @ViewBuilder
    private func row(_ contact: PhoneContact) -> some View {
        if let user = user(for: contact), let inviteNow {
            let isIn = alreadyIn.contains(user.id) || invitedHere.contains(user.id)
            HStack(spacing: Space.s12) {
                AvatarView(initials: contact.name.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(invitedHere.contains(user.id) ? "Invited" : alreadyIn.contains(user.id) ? "Already in this Jam'iya" : contact.phone)
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                if invitedHere.contains(user.id) {
                    BenahIconView(.check, size: 16).foregroundStyle(Color.benah.success)
                } else if !isIn {
                    Button {
                        Task {
                            sendingTo = user.id
                            if await inviteNow(user.id) { invitedHere.insert(user.id) }
                            sendingTo = nil
                        }
                    } label: {
                        Group {
                            if sendingTo == user.id { ProgressView() } else { Text("Invite") }
                        }
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .padding(.horizontal, Space.s12)
                        .padding(.vertical, 6)
                        .background(Color.benah.brandNavyTint, in: Capsule())
                        .largeTapArea()
                    }
                    .buttonStyle(.plain)
                    .disabled(sendingTo != nil || placesLeft <= 0)
                    .accessibilityLabel("Invite \(contact.name)")
                }
            }
            .padding(.vertical, 6)
            .opacity(alreadyIn.contains(user.id) ? 0.55 : 1)
        } else if let user = user(for: contact) {
            let isIn = alreadyIn.contains(user.id)
            let isChecked = selected.contains(user.id)
            Button {
                guard !isIn else { return }
                withAnimation(.snappy) {
                    if isChecked {
                        selected.remove(user.id)
                    } else if selected.count < placesLeft {
                        selected.insert(user.id)
                    }
                }
            } label: {
                HStack(spacing: Space.s12) {
                    AvatarView(initials: contact.name.initials)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contact.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text(isIn ? "Already in this Jam'iya" : contact.phone)
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    .multilineTextAlignment(fullNames ? .leading : .center)
                    Spacer()
                    if !isIn { roundTick(isChecked) }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .opacity(isIn ? 0.55 : 1)
            }
            .buttonStyle(.plain)
            .disabled(isIn)
            .accessibilityAddTraits(isChecked ? .isSelected : [])
        } else {
            HStack(spacing: Space.s12) {
                AvatarView(initials: contact.name.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Not on Benah")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                Button {
                    smsInvite = SMSInvite(phone: contact.phone, body: inviteText)
                } label: {
                    Text("Invite")
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                        .padding(.horizontal, Space.s12)
                        .padding(.vertical, 6)
                        .background(Color.benah.brandNavyTint, in: Capsule())
                        .largeTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(shareText == nil ? "Invite \(contact.name) to Benah"
                                                     : "Invite \(contact.name) with the join code")
            }
            .padding(.vertical, 6)
        }
    }

    // MARK: Saved groups (Your groups, task H5)

    /// "Family · 5", "Uni friends · 3": tap to tick everyone in the group (as many as fit).
    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s8) {
                ForEach(savedGroups) { group in
                    let members = group.personIds.filter { $0 != myId && !alreadyIn.contains($0) }
                    let allPicked = !members.isEmpty && members.allSatisfy(selected.contains)
                    Button {
                        tapList(group, members: members, allPicked: allPicked)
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
                    .accessibilityHint(allPicked ? "Untick everyone on this list" : "Tick everyone on this list")
                }
            }
        }
    }

    /// "My Groups": a row of circles (initials + name + people count). Tap one to tick
    /// everyone in it, tap again to untick; a ring and a tick show it is picked.
    private var groupCircles: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("My Groups")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Space.s12) {
                    ForEach(savedGroups) { group in
                        let members = group.personIds.filter { $0 != myId && !alreadyIn.contains($0) }
                        let allPicked = !members.isEmpty && members.allSatisfy(selected.contains)
                        Button {
                            tapList(group, members: members, allPicked: allPicked)
                        } label: {
                            groupCircle(group, peopleCount: members.count, isPicked: allPicked)
                        }
                        .buttonStyle(.plain)
                        .disabled(members.isEmpty)
                        .opacity(members.isEmpty ? 0.5 : 1)
                        .accessibilityLabel("\(group.name), \(members.count) people")
                        .accessibilityHint(allPicked ? "Untick everyone in this group" : "Tick everyone in this group")
                        .accessibilityAddTraits(allPicked ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func groupCircle(_ group: SavedGroup, peopleCount: Int, isPicked: Bool) -> some View {
        VStack(spacing: 6) {
            AvatarView(initials: group.name.initials, size: .large)
                .overlay {
                    if isPicked { Circle().strokeBorder(Color.benah.brandNavy, lineWidth: 2.5) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isPicked {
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

    /// All ticked → untick them all. They all fit → tick them all. Too many for the places
    /// left → ask which ones (ListMemberChooser), instead of quietly ticking the first few.
    private func tapList(_ group: SavedGroup, members: [String], allPicked: Bool) {
        let others = selected.subtracting(members).count      // ticked people not on this list
        let room = max(placesLeft - others, 0)
        if allPicked {
            withAnimation(.snappy) { selected.subtract(members) }
        } else if members.count <= room {
            withAnimation(.snappy) { selected.formUnion(members) }
        } else if room == 0 {
            listChoice = nil   // nothing fits; the faces row already shows the Jam'iya is full
        } else {
            listChoice = ListChoice(listName: group.name, members: members,
                                    alreadyPicked: selected.intersection(members), room: room)
        }
    }

    /// With a join code once the Jam'iya exists; before that, an invite to get the app.
    private var inviteText: String {
        shareText ?? "I'm starting a Jam'iya on Benah and want you in it. Download Benah and I'll send you the join code."
    }

    // MARK: Data

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let phoneContacts = await PhoneContacts.load()
        // Look up only the numbers in this phone's contacts, one small phoneIndex
        // document each. The rules don't allow reading every profile.
        usersByPhone = await PhoneContacts.benahUsers(withNumbers: phoneContacts.map(\.phone),
                                                      in: session.store)
        contacts = phoneContacts
    }

    /// Your groups load even when contacts are off: their members are already Benah users.
    private func loadSavedGroups() async {
        if showsSavedGroups, let myId {
            let groups = (try? await session.store.list(SavedGroup.self, in: FirestorePath.savedGroups(of: myId))) ?? []
            savedGroups = groups.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            await MemberNames.shared.load(Array(Set(groups.flatMap(\.personIds))), from: session.store)
        }
    }
}

// MARK: - Waiting room sheet

struct InvitePeopleView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selected: Set<String> = []
    @State private var isSending = false

    private var placesLeft: Int { jamiya.openPlaces }
    private var shareText: String {
        "Join my Jam'iya \"\(jamiya.name)\" on Benah: download the app, open the Jam'iya tab, tap + then Join with a code, and enter \(jamiya.joinCode)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    // Here and not in the navigation bar, which cuts a long name.
                    Text(jamiya.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textSecondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Invite members")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text("\(jamiya.memberIds.count) of \(jamiya.memberCount)")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    PeoplePicker(selected: $selected, alreadyIn: jamiya.memberIds, placesLeft: placesLeft,
                                 shareText: shareText, fullNames: true, inviteNow: { await inviteOne($0) })
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    // Each row's Invite sends straight away, so no "Send invitations" here.
                    ShareLink(item: shareText) {
                        Text("Share code")
                    }
                    .buttonStyle(.benah(.tertiary))
                }
            }
        }
        .toastHost()
    }

    /// One person, from their row's Invite button.
    private func inviteOne(_ userId: String) async -> Bool {
        guard let me = session.currentUser else { return false }
        do {
            try await JamiyaService(store: session.store, me: me).invite([userId], to: jamiya.id)
            toasts.show("Invitation sent",
                        tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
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

// MARK: - Text message invite

struct SMSInvite: Identifiable {
    let id = UUID()
    let phone: String
    let body: String
}

/// The system Messages composer, filled in with one recipient and the invite text.
struct MessageComposer: UIViewControllerRepresentable {
    let recipient: String
    let body: String
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [recipient]
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            onFinish()
        }
    }
}

/// The system share sheet for a piece of text.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let text: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
