// LammahPlanView.swift
// Figma: ConfirmedPlan, LammahDetails-FamilyWinterCamp / -CousinsFarmNight / -NeighboursDinner,
//        PadelKarakNight-ConfirmedGuest, LammahHome-PlanConfirmed, LammahHome-PlaceFirst-Confirmed
//        (all _GhufranShehab_202406259)
// Task: L8 · The confirmed plan
//
// What every member sees once the date and place are fixed, host included: one page, top to bottom:
//   • when and where (the Lammah's details)
//   • the costs, only when the place costs money (above the attendance question)
//   • the children question
// The host gets exactly that page until they answer. Then their page opens: who has answered
// (LammahAttendanceCard) in place of the question, and "Confirm everything" at the bottom.
// Once everything is confirmed this is the full details page, with no button at the bottom.
// A Lammah counts as completed only once its date and time are over (Lammah.isOver).

import SwiftUI

struct LammahPlanView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var busy = false
    /// My answer while I'm choosing: starts as my saved answer, or "no children".
    @State private var hasKids = false
    @State private var children = 0
    @State private var didLoad = false
    /// Host: I tapped "Change my answer".
    @State private var isChanging = false
    @State private var confirmAll = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { lammah.isHost(myId) }
    private var isCompleted: Bool { lammah.isOver }
    private var isMember: Bool { myId.map { lammah.memberIds.contains($0) } ?? false }
    /// The host answers once, then the question is replaced by who is coming.
    private var showsForm: Bool {
        isMember && !isCompleted && (!lammah.isFinalised || !hasAnswered) && (!isHost || !hasAnswered || isChanging)
    }
    private var isWeighted: Bool { lammah.confirmedVenue?.cost?.split == .weighted }

    private var hasAnswered: Bool { myId.flatMap { lammah.attendance?[$0] } != nil }
    private var savedChildren: Int { myId.flatMap { lammah.childrenCount[$0] } ?? 0 }
    private var chosenChildren: Int { hasKids ? children : 0 }
    /// Nothing to save: I answered already and haven't changed it.
    private var isUnchanged: Bool { hasAnswered && savedChildren == chosenChildren }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                if lammah.isCancelled {
                    Text("Benah's team closed this Lammah. You can still look at it, but nothing can be changed.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                if !lammah.isFinalised && !isCompleted && lammah.dateAgreedWithoutVote {
                    LammahAgreedDateBanner(lammah: lammah)
                }
                if !lammah.isCancelled || lammah.confirmedDate != nil || lammah.confirmedVenue != nil || lammah.hasCosts { whenAndWhere }
                // Once the host confirmed everything this is the full details page: who is coming
                // and what each person pays, instead of the attendance question.
                if lammah.isFinalised && !lammah.isCancelled { whoIsComing }
                if showsForm {
                    LammahAttendanceForm(hasKids: $hasKids, children: $children, isWeighted: isWeighted,
                                         childAgeLimit: lammah.childAgeLimit)
                }
                if isHost && !showsForm && !isCompleted && !lammah.isFinalised {
                    LammahAttendanceCard(lammah: lammah, onChangeMine: { isChanging = true })
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        // Question page and host page each open from the top.
        .id(showsForm)
        .benahScreenBackground()
        .safeAreaInset(edge: .bottom) {
            if !isCompleted { bottomBar }
        }
        .alert("Confirm everything for \(lammah.title)?", isPresented: $confirmAll) {
            Button("Confirm everything") { Task { await confirmEverything() } }
            Button("Not yet", role: .cancel) {}
        } message: {
            Text(lammah.hasCosts
                 ? "The numbers will be fixed and everyone will see their share of the costs."
                 : "The numbers will be fixed and everyone will be told it's all set.")
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            resetAnswer()
        }
    }

    private func resetAnswer() {
        hasKids = savedChildren > 0
        children = max(savedChildren, 1)
    }

    // MARK: - Details

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(isHost ? "You organise" : "From \(names.name(lammah.hostId))")
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.lammah)
                Text(lammah.title)
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if !lammah.description.isEmpty {
                    Text(lammah.description)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            Spacer(minLength: Space.s8)
            StatusBadge(lammah.stageText, tone: lammah.stageTone)
        }
    }

    private var whenAndWhere: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            if let day = lammah.confirmedDate {
                HStack(alignment: .top, spacing: Space.s12) {
                    LammahIconTile(icon: .calendar, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.lammahLongDay)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        if let parts = lammah.confirmedParts, parts.isTimeSet {
                            Text(parts.summary)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
            }
            if let venue = lammah.confirmedVenue {
                Divider()
                HStack(alignment: .top, spacing: Space.s12) {
                    LammahIconTile(icon: .pin, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(venue.name)
                            .benahFont(.title3)
                            .foregroundStyle(Color.benah.textPrimary)
                        if !venue.area.isEmpty {
                            Text(venue.area)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        if !venue.notes.isEmpty {
                            Text(venue.notes)
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                                .padding(.top, 2)
                        }
                        if let url = Self.mapURL(venue.mapLink) {
                            Link(destination: url) {
                                Text("Open in Maps")
                                    .benahFont(.labelM)
                                    .foregroundStyle(Color.benah.brandNavy)
                            }
                            .padding(.top, Space.s4)
                        }
                    }
                }
            }
            costsRows
        }
        .benahCard()
    }

    // MARK: - Costs (only when the Lammah costs money)

    /// The costs, in the same box as the date and place. Compact: the total first, then what it
    /// is made of. The place's name isn't repeated (it is in the details above). Each person's share appears once everything is confirmed.
    @ViewBuilder
    private var costsRows: some View {
        if lammah.hasCosts {
            Divider()
            HStack(alignment: .top, spacing: Space.s12) {
                LammahIconTile(icon: .banknote, size: 40)
                VStack(alignment: .leading, spacing: Space.s12) {
                    HStack {
                        Text("Costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                        Spacer()
                        if lammah.linkedQattahId != nil { StatusBadge("Linked Qattah", tone: .qattah) }
                        splitTag
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(lammah.sharedTotal.formatted())
                            .benahFont(.amountM)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text("in total")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    .accessibilityElement(children: .combine)

                    Divider()
                    if let cost = lammah.confirmedVenue?.cost {
                        costRow("Place", cost.price.formatted())
                        if let deposit = cost.deposit {
                            costRow("Deposit", deposit.formatted())
                        }
                        if let insurance = cost.insurance {
                            costRow("Insurance", insurance.formatted() + " · returned after")
                        }
                    }
                    ForEach(lammah.optionalCosts) { item in
                        costRow(item.title, item.amount.formatted() + (item.isShared ? "" : " each"))
                    }

                    if lammah.sharesVisible, let myId, let share = lammah.costShares()[myId] {
                        Divider()
                        costRow("Your share", share.formatted(), strong: true)
                    }

                    // Only Lammahs collected before Live groups have a linked Qattah.
                    if let qattahId = lammah.linkedQattahId, let myId, isHost || lammah.costShares()[myId] != nil {
                        NavigationLink {
                            QattahDetailView(qattahId: qattahId, title: "\(lammah.title) costs")
                        } label: {
                            linkLabel("Open Qattah")
                        }
                        .buttonStyle(.plain)
                    } else if isHost && !showsForm && !lammah.isCancelled {
                        Text("To collect the money, create a Qattah and pick this Lammah under My Groups (it has a green dot).")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
            }
        }
    }

    /// Equal or weighted, at the top right of the Costs box.
    private var splitTag: some View {
        Text(isWeighted ? "Weighted split" : "Equal split")
            .benahFont(.captionStrong)
            .foregroundStyle(BadgeTone.lammah.foreground)
            .padding(.horizontal, Space.s12)
            .padding(.vertical, Space.s8)
            .background(BadgeTone.lammah.background,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .fixedSize()
    }

    private func costRow(_ title: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(title).benahFont(strong ? .bodyMStrong : .bodyM).foregroundStyle(Color.benah.textSecondary)
            Spacer(minLength: Space.s8)
            Text(value).benahFont(strong ? .bodyMStrong : .bodyM).foregroundStyle(Color.benah.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func linkLabel(_ text: String) -> some View {
        HStack {
            Text(text).benahFont(.labelM).foregroundStyle(Color.benah.brandNavy)
            Spacer()
            BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.brandNavy)
        }
        .padding(.top, Space.s4)
        .contentShape(Rectangle())
    }

    // MARK: - Who is coming (after the host confirmed everything)

    private var goingIds: [String] { lammah.attendingIds }

    /// An icon with a number or a few words beside it.
    private func countLabel(_ icon: BenahIcon, _ text: String, color: Color,
                            style: BenahTextStyle = .labelM) -> some View {
        HStack(spacing: 6) {
            BenahIconView(icon, size: style == .title3 ? 18 : 14)
            Text(text).benahFont(style)
        }
        .foregroundStyle(color)
    }

    private var whoIsComing: some View {
        let adults = goingIds.count
        let kids = goingIds.reduce(0) { $0 + (lammah.childrenCount[$1] ?? 0) }
        return VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    Text("Who's coming").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    countLabel(.users, "\(adults + kids)", color: Color.benah.brandNavy, style: .title3)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(adults + kids) coming")
                }
                HStack(spacing: Space.s16) {
                    countLabel(.user, "\(adults) \(adults == 1 ? "adult" : "adults")", color: Color.benah.brandNavy)
                    if kids > 0 {
                        countLabel(.childFace, "\(kids) \(kids == 1 ? "child" : "children")", color: Color.benah.lammah)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(goingIds.enumerated()), id: \.element) { index, id in
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: names.name(id).initials)
                        Text(names.display(id, me: myId))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Spacer(minLength: 0)
                        if let count = lammah.childrenCount[id], count > 0 {
                            countLabel(.childFace, "+\(count) \(count == 1 ? "child" : "children")",
                                       color: Color.benah.lammah, style: .caption)
                                .padding(.horizontal, Space.s12)
                                .padding(.vertical, Space.s8)
                                .background(Color.benah.bgSunken, in: Capsule())
                        }
                    }
                    .padding(.vertical, Space.s12)
                    .overlay(alignment: .bottom) { if index < goingIds.count - 1 { Divider() } }
                }
            }
        }
        .benahCard()
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        // Nothing left to do once everything is confirmed.
        if isMember && (!lammah.isFinalised || showsForm) {
            BottomActionBar {
                if isHost && !showsForm && !lammah.isFinalised {
                    // Only once every member has answered about children.
                    Button {
                        confirmAll = true
                    } label: {
                        if busy { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Confirm everything") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy || !lammah.everyoneAnsweredAttendance)
                } else {
                    Button {
                        Task {
                            // Everyone stays on the plan after answering.
                            guard await saveChildren() else { return }
                            isChanging = false
                        }
                    } label: {
                        if busy {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(hasAnswered ? "Update" : "Confirm")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy || isUnchanged)
                    if isHost && isChanging {
                        Button("Cancel") {
                            resetAnswer()
                            isChanging = false
                        }
                        .buttonStyle(.benah(.tertiary))
                        .disabled(busy)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    /// Saves my answer. Returns true when it was saved.
    private func saveChildren() async -> Bool {
        guard let me = session.currentUser else { return false }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me)
                .setChildren(lammah.id, children: chosenChildren)
            toasts.show("Got it, thank you.", tone: .success, reduceMotion: reduceMotion)
            return true
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
            return false
        }
    }

    private func confirmEverything() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).confirmEverything(lammah.id)
            toasts.show("Everything is confirmed. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// "maps.app.goo.gl/abc" → https URL. Nil when empty or not a web address.
    private static func mapURL(_ link: String) -> URL? {
        let text = link.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let full = text.lowercased().hasPrefix("http") ? text : "https://\(text)"
        return URL(string: full)
    }
}
