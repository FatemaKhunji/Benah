// SwapViews.swift
// Figma (all _FatimaAhmed_202407451):
//   ScheduleSwaps, SwapType, Schedule-DirectRequestPending, Schedule-SwapDeclined,
//   Schedule-UpdatedAfterDirectSwap, CancelSwapRequest                       → ScheduleSwapsView
//   DirectSwapRequest                                                         → DirectSwapView      (J8)
//   SwapRequestReceivedYousif, DeclineSwapYousif, SwapAcceptedYousif,
//   GroupRequestReceivedNoor/Ahmed, GroupSwapAcceptedNoor, SwapAcceptedAhmed → IncomingSwapView
//   GroupSwapRequest, Schedule-GroupRequestPending, CancelGroupSwapRequest    → GroupSwapView       (J9)
//   Schedule-MembersAccepted, ChooseWhoToSwapWith, ConfirmSwapWithNoor/Ahmed,
//   Schedule-UpdatedAfterGroupSwap, NotChosenForSwapNoor/Ahmed                → ChooseWhoToSwapView (J9)
//
// Swaps happen when both members agree; the host doesn't approve them.
// Only turns that haven't been paid out yet can be swapped. One request at a time.

import SwiftUI

// MARK: - Reading the list of swap requests

extension Array where Element == SwapRequest {
    /// My newest request that isn't cancelled (pending, or recently answered).
    func latestOutgoing(from myId: String?) -> SwapRequest? {
        first { $0.fromUserId == myId && $0.status != .cancelled && $0.isRecent }
    }

    func pendingOutgoing(from myId: String?) -> SwapRequest? {
        first { $0.fromUserId == myId && $0.status == .pending }
    }

    /// Requests waiting for MY answer.
    func incoming(to myId: String?) -> [SwapRequest] {
        guard let myId else { return [] }
        return filter { $0.status == .pending && $0.fromUserId != myId && $0.toUserIds.contains(myId) && !$0.hasAnswered(myId) }
    }

    /// Group requests I said yes to, where the asker picked someone else.
    func notChosen(for myId: String?) -> [SwapRequest] {
        guard let myId else { return [] }
        return filter {
            $0.kind == .group && $0.status == .accepted && $0.acceptedBy != myId
                && ($0.acceptedIds ?? []).contains(myId) && $0.isRecent
        }
    }
}

extension SwapRequest {
    func hasAnswered(_ userId: String) -> Bool {
        (acceptedIds ?? []).contains(userId) || (declinedIds ?? []).contains(userId)
    }

    /// Answered requests stay on screen for 3 days, then disappear.
    var isRecent: Bool { status == .pending || createdAt > Date.now.addingTimeInterval(-3 * 24 * 3600) }

    var sentText: String { "sent " + createdAt.formatted(.relative(presentation: .named)) }
}

// MARK: - Banners (shown on the active round and the schedule)

/// Incoming requests and "you weren't chosen" notes.
struct SwapBanners: View {
    let jamiya: Jamiya
    let swaps: [SwapRequest]
    let myId: String?

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        // Only requests that can still be accepted (both turns unchanged since they were sent).
        ForEach(swaps.incoming(to: myId).filter { $0.isStillValid(in: jamiya) }) { request in
            NavigationLink {
                IncomingSwapView(jamiyaId: jamiya.id, request: request)
            } label: {
                HStack(spacing: Space.s12) {
                    BenahIconView(.swap, size: 20)
                        .foregroundStyle(Color.benah.jamiya)
                        .frame(width: 40, height: 40)
                        .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(incomingTitle(request))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text("Tap to see the request").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer()
                    BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
                }
                .benahCard()
            }
            .buttonStyle(.plain)
        }
        ForEach(swaps.notChosen(for: myId)) { request in
            NoticeCard(icon: .info,
                       title: "\(names.firstName(request.fromUserId)) swapped with someone else",
                       message: notChosenMessage(request),
                       tone: .info)
        }
    }
}

extension SwapBanners {
    fileprivate func notChosenMessage(_ request: SwapRequest) -> String {
        let winner = request.acceptedBy.map { names.name($0) } ?? "Another member"
        return "\(winner) accepted \(names.firstName(request.fromUserId))'s request first. Your turn stays the same."
    }

    fileprivate func incomingTitle(_ request: SwapRequest) -> String {
        let asker = names.name(request.fromUserId)
        if request.kind == .direct { return "\(asker) asked to swap turns" }
        return "\(asker) would like \(request.wantsLater == false ? "an earlier" : "a later") turn"
    }
}

// MARK: - Schedule & swaps

struct ScheduleSwapsView: View {
    let jamiyaId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Destination: Hashable { case direct, group }

    @State private var jamiya: Jamiya?
    @State private var swaps: [SwapRequest] = []
    @State private var showRequestSheet = false
    @State private var chosenKind: Destination?
    @State private var destination: Destination?
    @State private var confirmCancel = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        Group {
            if let jamiya { content(jamiya) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .benahScreenBackground()
        .navigationTitle("Schedule & swaps")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .sheet(isPresented: $showRequestSheet, onDismiss: {
            destination = chosenKind
            chosenKind = nil
        }) {
            if let jamiya { requestSheet(jamiya) }
        }
        .navigationDestination(item: $destination) { kind in
            if let jamiya {
                switch kind {
                case .direct: DirectSwapView(jamiya: jamiya, swaps: swaps)
                case .group: GroupSwapView(jamiya: jamiya, swaps: swaps)
                }
            }
        }
        .alert("Cancel your swap request?", isPresented: $confirmCancel) {
            Button("Cancel request", role: .destructive) { Task { await cancelPending() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Nobody will be able to accept it any more. You can send a new request afterwards.")
        }
        .task { await listenJamiya() }
        .task { await listenSwaps() }
    }

    private func content(_ jamiya: Jamiya) -> some View {
        let myTurn = myId.flatMap { jamiya.turns[$0] }
        let pending = swaps.pendingOutgoing(from: myId)
        let canRequest = myTurn.map { jamiya.canSwap(round: $0) } ?? false

        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Your turn").benahFont(.overline).foregroundStyle(Color.benah.jamiya)
                    Text(myTurn.map { "Round \($0) · \(jamiya.longMonth(ofRound: $0))" } ?? "No turn yet")
                        .benahFont(.title2)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                .padding(Space.s16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .accessibilityElement(children: .combine)

                if let latest = swaps.latestOutgoing(from: myId) { outgoingCard(latest, jamiya: jamiya) }
                SwapBanners(jamiya: jamiya, swaps: swaps, myId: myId)

                PayoutScheduleCard(jamiya: jamiya, myId: myId, note: "\(jamiya.payout.formatted()) each")

                Text("Swaps happen when both members agree. The host doesn't need to approve them. Turns that are already paid out can't be swapped.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button("Request a swap") { showRequestSheet = true }
                    .buttonStyle(.benah(.primary))
                    .disabled(pending != nil || !canRequest)
                    .needsConnection()
                if pending != nil {
                    Text("You can request another swap after this one is answered or cancelled.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                } else if !canRequest {
                    Text("Your turn has already been paid out, so it can't be swapped.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    // MARK: My request's status

    @ViewBuilder
    private func outgoingCard(_ request: SwapRequest, jamiya: Jamiya) -> some View {
        let myTurn = myId.flatMap { jamiya.turns[$0] }
        switch (request.kind, request.status) {
        case (.direct, .pending):
            let other = request.toUserIds.first ?? ""
            statusCard(title: "Waiting for \(names.firstName(other)) to reply",
                       detail: "Your Round \(request.fromRound ?? 0) ↔ their Round \(jamiya.turns[other] ?? 0) · \(request.sentText)",
                       badge: "Pending", tone: .warning, showsCancel: true)
        case (.group, .pending):
            let accepted = request.acceptedIds ?? []
            if accepted.isEmpty {
                statusCard(title: "Waiting for the group to reply",
                           detail: "Asking for \(request.wantsLater == false ? "an earlier" : "a later") turn · sent to \(request.toUserIds.count) members",
                           badge: "Pending", tone: .warning, showsCancel: true)
            } else {
                VStack(alignment: .leading, spacing: Space.s12) {
                    statusCard(title: "\(accepted.count) member\(accepted.count == 1 ? "" : "s") accepted",
                               detail: "Sent to \(request.toUserIds.count) members · choose who to swap with",
                               badge: "Ready", tone: .success, showsCancel: true)
                    NavigationLink("Choose who to swap with") {
                        ChooseWhoToSwapView(jamiyaId: jamiya.id, request: request)
                    }
                    .buttonStyle(.benah(.primary))
                }
            }
        case (.direct, .declined):
            NoticeCard(icon: .info, title: "\(names.firstName(request.toUserIds.first ?? "")) declined your request",
                       message: "Your turn stays \(roundText(myTurn, in: jamiya, fallback: "the same")). You can ask the whole group instead.",
                       tone: .warning)
        case (_, .accepted):
            NoticeCard(icon: .check,
                       title: request.kind == .direct ? "Swap complete" : "You swapped with \(names.firstName(request.acceptedBy ?? ""))",
                       message: "Your turn is now \(roundText(myTurn, in: jamiya, fallback: "updated")).",
                       tone: .success)
        default:
            EmptyView()
        }
    }

    private func roundText(_ round: Int?, in jamiya: Jamiya, fallback: String) -> String {
        guard let round else { return fallback }
        return jamiya.roundText(round)
    }

    private func statusCard(title: String, detail: String, badge: String, tone: BadgeTone, showsCancel: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                BenahIconView(.swap, size: 20)
                    .foregroundStyle(Color.benah.jamiya)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                StatusBadge(badge, tone: tone)
            }
            if showsCancel {
                Button("Cancel request") { confirmCancel = true }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .benahCard()
    }

    // MARK: Request a swap (bottom sheet)

    private func requestSheet(_ jamiya: Jamiya) -> some View {
        let myTurn = myId.flatMap { jamiya.turns[$0] } ?? 0
        return VStack(alignment: .leading, spacing: Space.s16) {
            Text("Request a swap").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
            Text("Your turn is \(jamiya.roundText(myTurn)). How would you like to ask?")
                .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            sheetOption(icon: .user, title: "Ask a specific member",
                        detail: "Choose the turn you want and send a direct request") {
                chosenKind = .direct
                showRequestSheet = false
            }
            Divider()
            sheetOption(icon: .users, title: "Ask the whole group",
                        detail: "Say if you want an earlier or later turn, anyone can accept") {
                chosenKind = .group
                showRequestSheet = false
            }
        }
        .padding(Space.s20)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    private func sheetOption(icon: BenahIcon, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                BenahIconView(icon, size: 20)
                    .foregroundStyle(Color.benah.jamiya)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Data

    private func listenJamiya() async {
        guard let service else { return }
        do {
            for try await latest in service.watch(jamiyaId) {
                jamiya = latest
                if let latest { await names.load(latest.memberIds, from: session.store) }
            }
        } catch {}
    }

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiyaId) { swaps = items }
        } catch {}
    }

    private func cancelPending() async {
        guard let service, let pending = swaps.pendingOutgoing(from: myId) else { return }
        do {
            try await service.cancel(pending, in: jamiyaId)
            toasts.show("Swap request cancelled", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - J8 · Direct swap

struct DirectSwapView: View {
    let jamiya: Jamiya
    let swaps: [SwapRequest]

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedUser: String?
    @State private var message = ""
    @State private var isSending = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var myTurn: Int { myId.flatMap { jamiya.turns[$0] } ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                HStack {
                    Text("Your turn").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    Text(jamiya.roundText(myTurn)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.jamiya)
                }
                Text("Choose the turn you want").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)

                ForEach(jamiya.allRounds.filter { $0 != myTurn }, id: \.self) { round in
                    if let owner = jamiya.recipient(ofRound: round) {
                        SelectableCard(isSelected: selectedUser == owner, isLocked: !jamiya.canSwap(round: round),
                                       action: { selectedUser = owner }) {
                            AvatarView(initials: names.name(owner).initials)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(names.name(owner)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                                Text("\(jamiya.roundText(round)) · \(round < myTurn ? "earlier" : "later")")
                                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                    }
                }

                if let selectedUser, let theirTurn = jamiya.turns[selectedUser] {
                    BenahTextArea(label: "Message to \(names.firstName(selectedUser))", text: $message,
                                  placeholder: "Say why you'd like to swap (optional)")
                    VStack(alignment: .leading, spacing: Space.s8) {
                        Text("After the swap").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
                        InfoRow(label: "You", value: jamiya.roundText(theirTurn))
                        InfoRow(label: names.name(selectedUser), value: jamiya.roundText(myTurn))
                    }
                    .benahCard()
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .scrollDismissesKeyboard(.interactively)
        .benahScreenBackground()
        .navigationTitle("Swap with a member")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(selectedUser.map { "Send request to \(names.firstName($0))" } ?? "Send request") }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: selectedUser != nil))
                .disabled(isSending)
            }
        }
    }

    private func send() async {
        guard let selectedUser else {
            toasts.show("Choose a member first", tone: .info, reduceMotion: reduceMotion)
            return
        }
        guard let me = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await JamiyaService(store: session.store, me: me)
                .requestDirectSwap(in: jamiya, with: selectedUser, message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                   existing: swaps)
            toasts.show("Swap request sent to \(names.firstName(selectedUser))", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - J9 · Ask the group

struct GroupSwapView: View {
    let jamiya: Jamiya
    let swaps: [SwapRequest]

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var wantsLater: Bool?
    @State private var message = ""
    @State private var showErrors = false
    @State private var isSending = false

    private var myId: String? { session.currentUser?.id }
    private var myTurn: Int { myId.flatMap { jamiya.turns[$0] } ?? 0 }
    private var earlier: [String] { myId.map { jamiya.swapCandidates(for: $0, later: false) } ?? [] }
    private var later: [String] { myId.map { jamiya.swapCandidates(for: $0, later: true) } ?? [] }
    private var recipients: [String] { wantsLater == true ? later : (wantsLater == false ? earlier : []) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                HStack {
                    Text("Your turn").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    Text(jamiya.roundText(myTurn)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.jamiya)
                }
                Text("What would you like?").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)

                HStack(spacing: Space.s12) {
                    directionCard(later: false, icon: .arrowUp, title: "Earlier turn", ids: earlier)
                    directionCard(later: true, icon: .arrowDown, title: "Later turn", ids: later)
                }

                BenahTextArea(label: "Message to the group", text: $message,
                              placeholder: "e.g. I'd prefer a turn after April because of tuition fees.",
                              isRequired: true,
                              error: showErrors && message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "Tell the group why you'd like to swap" : nil)

                if wantsLater != nil {
                    NoticeCard(icon: .info,
                               title: "Sent to the \(recipients.count) member\(recipients.count == 1 ? "" : "s") with \(wantsLater == true ? "later" : "earlier") turns.",
                               message: "You choose from everyone who accepts.", tone: .info)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .scrollDismissesKeyboard(.interactively)
        .benahScreenBackground()
        .navigationTitle("Ask the group")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    Task { await post() }
                } label: {
                    if isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Post to group") }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: wantsLater != nil))
                .disabled(isSending)
            }
        }
    }

    private func directionCard(later: Bool, icon: BenahIcon, title: String, ids: [String]) -> some View {
        let isSelected = wantsLater == later
        let rounds = ids.compactMap { jamiya.turns[$0] }.sorted()
        let detail: String = {
            guard let first = rounds.first, let last = rounds.last else { return "None available" }
            return first == last ? "Round \(first) only" : "Rounds \(first) – \(last)"
        }()

        return Button { wantsLater = later } label: {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    BenahIconView(icon, size: 18).foregroundStyle(Color.benah.jamiya)
                    Spacer()
                    RadioView(isSelected: isSelected)
                }
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.benah.jamiyaTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.jamiyaSolid : Color.benah.borderDefault, lineWidth: isSelected ? 1.5 : 1)
            }
            .opacity(ids.isEmpty ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(ids.isEmpty)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func post() async {
        guard let wantsLater else {
            toasts.show("Choose earlier or later first", tone: .info, reduceMotion: reduceMotion)
            return
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            showErrors = true
            return
        }
        guard let me = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await JamiyaService(store: session.store, me: me)
                .requestGroupSwap(in: jamiya, wantsLater: wantsLater, message: text, existing: swaps)
            toasts.show("Posted to \(recipients.count) members", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - Someone asked me

struct IncomingSwapView: View {
    let jamiyaId: String
    let request: SwapRequest

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var jamiya: Jamiya?
    @State private var confirmDecline = false
    @State private var isWorking = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var asker: String { names.name(request.fromUserId) }
    private var myRoundText: String {
        guard let jamiya, let myId, let mine = jamiya.turns[myId] else { return "the same" }
        return jamiya.roundText(mine)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s12) {
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: asker.initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(request.kind == .direct
                                 ? "\(asker) asked to swap turns"
                                 : "\(asker) would like \(request.wantsLater == false ? "an earlier" : "a later") turn")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("\(jamiya?.name ?? "") · \(request.createdAt.formatted(.relative(presentation: .named)))")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    if let message = request.message, !message.isEmpty {
                        Text("“\(message)”")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textPrimary)
                            .padding(Space.s12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    }
                }
                .benahCard()

                if let jamiya, let myId, let mine = jamiya.turns[myId], let theirs = jamiya.turns[request.fromUserId] {
                    VStack(alignment: .leading, spacing: Space.s8) {
                        Text("Now").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
                        InfoRow(label: "You", value: "\(jamiya.roundText(mine)) · payout \(jamiya.date(ofRound: mine).benahShortDay)")
                        InfoRow(label: asker, value: "\(jamiya.roundText(theirs)) · payout \(jamiya.date(ofRound: theirs).benahShortDay)")
                        Divider().overlay(Color.benah.borderDefault)
                        Text("After the swap").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
                        InfoRow(label: "You", value: "\(jamiya.roundText(theirs)) · payout \(jamiya.date(ofRound: theirs).benahShortDay)")
                        InfoRow(label: asker, value: "\(jamiya.roundText(mine)) · payout \(jamiya.date(ofRound: mine).benahShortDay)")
                    }
                    .benahCard()
                    Text("Payment days and amounts stay the same for everyone.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }

                if request.kind == .group {
                    NoticeCard(icon: .info, title: "\(names.firstName(request.fromUserId)) chooses from everyone who accepts",
                               message: "If they pick someone else, your turn stays the same.", tone: .info)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle(request.kind == .direct ? "Swap request" : "Group swap request")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button("Accept swap") { Task { await answer(accept: true) } }
                    .buttonStyle(.benah(.primary))
                    .needsConnection()
                Button("Decline") { confirmDecline = true }
                    .buttonStyle(.benah(.secondary))
            }
            .disabled(isWorking)
        }
        .alert("Decline \(names.firstName(request.fromUserId))'s request?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive) { Task { await answer(accept: false) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your turn stays \(myRoundText). \(names.firstName(request.fromUserId)) will be told.")
        }
        .task {
            guard let me = session.currentUser else { return }
            jamiya = try? await JamiyaService(store: session.store, me: me).latest(jamiyaId)
        }
    }

    private func answer(accept: Bool) async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.respond(to: request, accept: accept, in: jamiyaId)
            if !accept {
                toasts.show("Request declined", tone: .info, reduceMotion: reduceMotion)
            } else if request.kind == .direct {
                let updated = try? await service.latest(jamiyaId)
                var newTurn = "updated"
                if let updated, let round = updated.turns[me.id] { newTurn = updated.roundText(round) }
                toasts.show("Turns swapped. You now receive the payout in \(newTurn)", tone: .success, reduceMotion: reduceMotion)
            } else {
                toasts.show("You accepted. \(names.firstName(request.fromUserId)) will choose who to swap with.",
                            tone: .success, reduceMotion: reduceMotion)
            }
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - J9 · Choose who to swap with

struct ChooseWhoToSwapView: View {
    let jamiyaId: String
    let request: SwapRequest

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var jamiya: Jamiya?
    @State private var selected: String?
    @State private var confirmSwap = false
    @State private var isWorking = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var accepted: [String] { request.acceptedIds ?? [] }
    private var notReplied: [String] { request.toUserIds.filter { !request.hasAnswered($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Asking for \(request.wantsLater == false ? "an earlier" : "a later") turn")
                        .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Sent to \(request.toUserIds.count) members · choose who to swap with below")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                if let jamiya, let myId, let mine = jamiya.turns[myId] {
                    HStack {
                        Text("Your turn").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                        Spacer()
                        Text(jamiya.roundText(mine)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.jamiya)
                    }
                }
                Text("Members who accepted").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                ForEach(accepted, id: \.self) { uid in
                    SelectableCard(isSelected: selected == uid, action: { selected = uid }) {
                        AvatarView(initials: names.name(uid).initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(names.name(uid)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Text("\(roundLabel(uid)) · accepted")
                                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                }
                if !notReplied.isEmpty {
                    Text("\(names.list(notReplied, firstNamesOnly: true)) \(notReplied.count == 1 ? "hasn't" : "haven't") replied yet.")
                        .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Choose who to swap with")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    if selected == nil {
                        toasts.show("Choose a member first", tone: .info, reduceMotion: reduceMotion)
                    } else {
                        confirmSwap = true
                    }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Continue") }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: selected != nil))
                .disabled(isWorking)
            }
        }
        .alert("Swap with \(selected.map { names.firstName($0) } ?? "")?", isPresented: $confirmSwap) {
            Button("Swap") { Task { await swap() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .task {
            guard let me = session.currentUser else { return }
            jamiya = try? await JamiyaService(store: session.store, me: me).latest(jamiyaId)
        }
    }

    private func roundLabel(_ uid: String) -> String {
        guard let jamiya, let round = jamiya.turns[uid] else { return "–" }
        return jamiya.roundText(round)
    }

    private var confirmMessage: String {
        guard let jamiya, let selected, let myId, let mine = jamiya.turns[myId], let theirs = jamiya.turns[selected] else {
            return "Your turns will be swapped."
        }
        return "You'll receive the payout in \(jamiya.roundText(theirs)) and \(names.firstName(selected)) in \(jamiya.roundText(mine)). Everyone else who accepted will be told."
    }

    private func swap() async {
        guard let selected, let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await JamiyaService(store: session.store, me: me).completeGroupSwap(request, with: selected, in: jamiyaId)
            toasts.show("You swapped with \(names.firstName(selected))", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
