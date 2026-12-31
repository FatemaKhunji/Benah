// ChooseTurnView.swift
// Figma: ChooseYourTurn_FatimaAhmed_202407451, ChooseATurnFirst_FatimaAhmed_202407451,
//        Waiting-TurnConfirmedHost_FatimaAlrafaei_202406461
// Task: J4 · Choose turns & start
//
// Turns & swaps: one screen for the payout schedule, picking a turn and swaps.
// The months are a grid. Before the start: tap a free one to pick or move to it, a taken one to ask for a swap
// (without a turn yet: to ask for that month. If its owner agrees, they pick another one: GiveTurnSheet).
// After the start: paid rounds are locked, the others offer Swap, plus "anyone
// earlier or later". Requests to answer are on top, my latest request at the bottom.

import SwiftUI

struct ChooseTurnView: View {
    let jamiyaId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var jamiya: Jamiya?
    @State private var selectedTurn: Int?
    @State private var isSaving = false
    @State private var swaps: [SwapRequest] = []
    /// The occupied turn the member is asking to swap into (confirmation sheet).
    @State private var swapTarget: Int?
    /// The optional note in that sheet.
    @State private var swapNote = ""
    /// Without a turn yet: whose month it was when I tapped it, so I never ask someone else.
    @State private var askedOwner: String?
    @State private var showAnyone = false
    /// A member who accepted my request to anyone: confirm swapping with them.
    @State private var chooseOwner: String?
    @State private var confirmCancel = false
    /// A round that is over, to see who paid.
    @State private var openRound: Int?

    private var myId: String? { session.currentUser?.id }
    private var names: MemberNames { MemberNames.shared }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        Group {
            if let jamiya {
                content(jamiya)
            } else {
                TurnsSkeleton(columns: typeSize.isAccessibilitySize ? 1 : 3)
            }
        }
        .benahScreenBackground()
        .navigationTitle("Turns & swaps")
        .navigationBarTitleDisplayMode(.inline)
        .task { await listen() }
        .task { await listenSwaps() }
        .navigationDestination(item: $openRound) { round in
            if let jamiya { JamiyaRoundView(jamiya: jamiya, round: round, myId: myId ?? "") }
        }
        .sheet(item: Binding(get: { swapTarget.map(SwapTarget.init) }, set: { swapTarget = $0?.turn })) { target in
            if let jamiya { swapSheet(target.turn, in: jamiya) }
        }
        .onChange(of: jamiya) { closeOldAsk() }
        .alert(chooseTitle, isPresented: Binding(get: { chooseOwner != nil }, set: { if !$0 { chooseOwner = nil } })) {
            // Read the member now: closing the alert clears chooseOwner before the Task runs.
            Button("Swap") { let owner = chooseOwner; Task { await completeChosen(owner) } }
                .needsConnection()
            Button("Cancel", role: .cancel) { chooseOwner = nil }
        } message: {
            Text(chooseMessage)
        }
        .alert("Cancel your swap request?", isPresented: $confirmCancel) {
            Button("Cancel request", role: .destructive) { Task { await cancelMyRequest() } }
                .needsConnection()
            Button("Keep it", role: .cancel) {}
        }
        .sheet(isPresented: $showAnyone) {
            if let jamiya { SwapMyTurnSheet(jamiya: jamiya, swaps: swaps) }
        }
    }

    private struct SwapTarget: Identifiable { let turn: Int; var id: Int { turn } }

    /// My pending, still-valid request (one at a time).
    private func myPendingRequest(in jamiya: Jamiya) -> SwapRequest? {
        swaps.first { $0.fromUserId == myId && $0.isStillValid(in: jamiya) }
    }

    /// I've joined and have no turn: I can ask for a month that's taken, one at a time.
    private func askState(_ turn: Int, in jamiya: Jamiya) -> TurnTile.SwapState {
        guard let myId, jamiya.status == .waiting, jamiya.joinedIds.contains(myId),
              takenByName(turn, in: jamiya) != nil else { return .none }
        guard let pending = myPendingRequest(in: jamiya) else { return .canAsk }
        return pending.toRound == turn ? .requested : .none
    }

    private func swapState(_ turn: Int, in jamiya: Jamiya) -> TurnTile.SwapState {
        if let myId, jamiya.turns[myId] == nil { return askState(turn, in: jamiya) }
        guard let myId, let mine = jamiya.turns[myId], jamiya.canSwap(round: mine),
              takenByName(turn, in: jamiya) != nil, jamiya.canSwap(round: turn) else { return .none }
        let owner = jamiya.recipient(ofRound: turn)
        // Checked first: they accepted my request to anyone, so I choose by tapping the
        // green Swap on their month (even if they also have a request of their own open).
        if let pending = myPendingRequest(in: jamiya) {
            if pending.kind == .group {
                return owner.map { (pending.acceptedIds ?? []).contains($0) } == true ? .accepted : .none
            }
            return pending.toRound == turn ? .requested : .none
        }
        // They asked me and I haven't answered yet: answer their card at the top instead.
        if let owner,
           swaps.contains(where: { $0.fromUserId == owner && $0.toUserIds.contains(myId)
               && !$0.hasAnswered(myId) && $0.isStillValid(in: jamiya) }) {
            return .none
        }
        return .canRequest
    }

    // MARK: - Layout

    private func content(_ jamiya: Jamiya) -> some View {
        let myTurn = myId.flatMap { jamiya.turns[$0] }
        let canPick = jamiya.status == .waiting && (myTurn == nil || jamiya.allowsDirectTurnChange())
        let canAskAnyone = myTurn.map { jamiya.canSwap(round: $0) } == true
            && swaps.pendingOutgoing(from: myId) == nil
        let outgoing = swaps.latestOutgoing(from: myId)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s12) {
                if myTurn == nil {
                    Text("Choose your turn")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }
                Text("\(jamiya.name) · \(jamiya.shownPayout.formatted()) payout each")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Space.s4)

                SwapBanners(jamiya: jamiya, swaps: swaps, myId: myId)

                if myTurn != nil, jamiya.status == .waiting, !jamiya.allowsDirectTurnChange() {
                    NoticeCard(icon: .info, title: "The rotation is starting",
                               message: "You can't change your turn now, but you can ask someone to swap.",
                               tone: .info)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s8), count: typeSize.isAccessibilitySize ? 1 : 3),
                          spacing: Space.s8) {
                    ForEach(jamiya.allRounds, id: \.self) { turn in tile(turn, in: jamiya, isMine: myTurn == turn, canPick: canPick) }
                }

                if canAskAnyone {
                    Button("Ask anyone earlier or later") { showAnyone = true }
                        .buttonStyle(.benah(.tertiary))
                        .needsConnection()
                }

                // My open request to anyone: a small Cancel under the list.
                if let pending = myPendingRequest(in: jamiya), pending.kind == .group {
                    CancelSwapLink(jamiyaId: jamiya.id, request: pending)
                }
                // Recently answered (declined / swapped). A pending one is shown on the rows.
                if let outgoing, outgoing.status != .pending {
                    OutgoingSwapCard(jamiya: jamiya, request: outgoing, myId: myId)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            // Shown when picking a first turn, or once a different free turn is tapped.
            if canPick && (myTurn == nil || (selectedTurn != nil && selectedTurn != myTurn)) { pickBar(jamiya) }
        }
    }

    private func tile(_ turn: Int, in jamiya: Jamiya, isMine: Bool, canPick: Bool) -> some View {
        let takenBy = takenByName(turn, in: jamiya)
        let swap = swapState(turn, in: jamiya)
        let action: (() -> Void)?
        switch swap {
        case .canRequest: action = { swapNote = ""; askedOwner = nil; swapTarget = turn }
        case .canAsk: action = { swapNote = ""; askedOwner = jamiya.recipient(ofRound: turn); swapTarget = turn }
        case .accepted: action = { chooseOwner = jamiya.recipient(ofRound: turn) }
        case .requested: action = { confirmCancel = true }
        case .none:
            if jamiya.isOver(round: turn) {
                action = jamiya.hasRecord(ofRound: turn) ? { openRound = turn } : nil
            } else {
                action = takenBy == nil && canPickFreeTurn(turn, in: jamiya) ? { selectedTurn = turn } : nil
            }
        }
        // Asking, choosing and cancelling a swap need a connection.
        let isOff = swap != .none && !Connectivity.shared.isOnline
        return TurnTile(turn: turn, month: jamiya.shortMonth(ofRound: turn), takenBy: takenBy,
                        isSelected: canPick && selectedTurn == turn, isMine: isMine, lockedNote: lockedNote(turn, in: jamiya),
                        isOver: jamiya.isOver(round: turn), swapState: swap, action: isOff ? nil : action)
    }

    private func pickBar(_ jamiya: Jamiya) -> some View {
            BottomActionBar {
                HStack {
                    Text("Your choice")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    Text(selectedTurn.map { jamiya.roundText($0) } ?? "None selected")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(selectedTurn == nil ? Color.benah.textSecondary : Color.benah.textPrimary)
                }
                .padding(.bottom, Space.s4)

                // Looks disabled until a turn is chosen, but still tappable so we can
                // explain why (Figma: "Choose a turn first" toast).
                Button {
                    Task { await confirm() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Confirm my turn") }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: selectedTurn != nil && Connectivity.shared.isOnline))
                .disabled(isSaving)
                .needsConnection()
            }
    }

    /// Paid or current rounds once it has started: locked.
    private func lockedNote(_ turn: Int, in jamiya: Jamiya) -> String? {
        guard jamiya.status != .waiting else { return nil }
        if jamiya.isOver(round: turn) {
            let unpaid = jamiya.unpaidCount(inRound: turn)
            let unanswered = jamiya.unansweredCount(inRound: turn)
            return unpaid > 0 ? "\(unpaid) unpaid" : unanswered > 0 ? "\(unanswered) not confirmed" : "Paid out"
        }
        return turn == jamiya.currentRound ? "Current" : nil
    }

    /// A free turn can be picked if I have none yet, or while direct changes are still open.
    private func canPickFreeTurn(_ turn: Int, in jamiya: Jamiya) -> Bool {
        guard jamiya.status == .waiting else { return false }
        guard let myId, let mine = jamiya.turns[myId], mine != turn else { return true }
        return jamiya.allowsDirectTurnChange()
    }

    // MARK: - Swap request sheet

    private func swapSheet(_ turn: Int, in jamiya: Jamiya) -> some View {
        let owner = jamiya.recipient(ofRound: turn) ?? ""
        let mine = myId.flatMap { jamiya.turns[$0] }
        let month = jamiya.shortMonth(ofRound: turn)
        let ownerName = names.firstName(owner)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text(mine == nil ? "Ask \(ownerName) for \(month)?" : "Ask \(ownerName) to swap?")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(mine.map { "You'd get \(jamiya.roundInText(turn)) and \(ownerName) gets \(jamiya.roundInText($0)). Nothing changes until \(ownerName) accepts." }
                     ?? "If \(ownerName) agrees, \(month) is yours and \(ownerName) picks another free month. Nothing changes until then.")
                    .fixedSize(horizontal: false, vertical: true)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                BenahTextArea(label: "Note (optional)", text: $swapNote,
                              placeholder: "e.g. I'd prefer a later month", maxLength: 140, showsCounter: false)
                Button {
                    guard !isSaving else { return } // one request, however fast the taps
                    isSaving = true
                    Task { await requestSwap(turn) }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text(mine == nil ? "Send request" : "Send swap request") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
                .needsConnection()
                Button("Cancel") { swapTarget = nil }
                    .buttonStyle(.benah(.tertiary))
            }
            .padding(Space.s20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.height(460), .large])
        .presentationDragIndicator(.visible)
        .benahScreenBackground()
    }

    private func requestSwap(_ turn: Int) async {
        guard let service else { isSaving = false; return }
        isSaving = true
        defer { isSaving = false }
        do {
            let note = swapNote.trimmingCharacters(in: .whitespacesAndNewlines)
            let asks = myId.flatMap { jamiya?.turns[$0] } == nil
            let request = if asks, let askedOwner {
                try await service.askForTurn(turn, of: askedOwner, in: jamiyaId, message: note)
            } else {
                try await service.requestTurnSwap(turn, in: jamiyaId, message: note)
            }
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            swapTarget = nil
            let owner = request.toUserIds.first.map { names.firstName($0) } ?? "They"
            toasts.show(asks ? "Request sent to \(owner)" : "Swap request sent to \(owner)", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// The month I'm about to ask for changed hands or became free, or I have a turn now.
    private func closeOldAsk() {
        guard let turn = swapTarget, let asked = askedOwner, let jamiya, !isSaving else { return }
        let owner = jamiya.recipient(ofRound: turn)
        guard owner != asked || jamiya.status != .waiting || myId.flatMap({ jamiya.turns[$0] }) != nil else { return }
        swapTarget = nil
        guard owner != asked, owner != myId else { return }
        let month = jamiya.shortMonth(ofRound: turn)
        toasts.show(owner == nil ? "\(month) is free now. You can pick it." : "\(month) isn't \(names.firstName(asked))'s any more.",
                    tone: .info, reduceMotion: reduceMotion)
    }

    private var chooseTitle: String {
        "Swap with \(chooseOwner.map { names.firstName($0) } ?? "")?"
    }

    private var chooseMessage: String {
        guard let jamiya, let owner = chooseOwner, let turn = jamiya.turns[owner] else { return "" }
        return "You'll get \(jamiya.roundInText(turn)). The others who accepted keep their turns."
    }

    private func completeChosen(_ owner: String?) async {
        guard let service, let jamiya, let owner,
              let request = myPendingRequest(in: jamiya) else { return }
        chooseOwner = nil
        do {
            try await service.completeGroupSwap(request, with: owner, in: jamiyaId)
            toasts.show("You swapped with \(names.firstName(owner))", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func cancelMyRequest() async {
        guard let service, let jamiya, let request = myPendingRequest(in: jamiya) else { return }
        do {
            try await service.cancel(request, in: jamiyaId)
            toasts.show(request.asksForTurn ? "Request cancelled" : "Swap request cancelled", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func listenSwaps() async {
        guard let service else { return }
        do {
            for try await items in service.watchSwaps(jamiyaId) { swaps = items }
        } catch {}
    }

    // MARK: - Data

    private func listen() async {
        guard let service else { return }
        do {
            for try await latest in service.watch(jamiyaId) {
                guard let latest else { continue }
                // First load, or my turn just changed (a swap went through): start from my
                // own turn, so the old one doesn't show "was just taken" and no leftover
                // "Confirm my turn" bar appears.
                if let myId, let current = latest.turns[myId], jamiya == nil || jamiya?.turns[myId] != current {
                    selectedTurn = current
                }
                jamiya = latest
                await names.load(latest.memberIds, from: session.store)
                if let selected = selectedTurn, takenByName(selected, in: latest) != nil {
                    selectedTurn = nil
                    toasts.show("Round \(selected) was just taken. Pick another.", tone: .info, reduceMotion: reduceMotion)
                }
            }
        } catch {
            toasts.show("Couldn't load this Jam'iya", tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func confirm() async {
        guard let turn = selectedTurn else {
            toasts.show("Choose a turn first", tone: .info, reduceMotion: reduceMotion)
            return
        }
        guard let service else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.chooseTurn(turn, in: jamiyaId)
            toasts.show("Round \(turn) is yours.",
                        tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            if case .turnTaken? = error as? JamiyaError { selectedTurn = nil }
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    /// Name of whoever has this turn, or nil if it's free. My own turn counts as free
    /// so I can move to another one before the Jam'iya starts.
    private func takenByName(_ turn: Int, in jamiya: Jamiya) -> String? {
        guard let owner = jamiya.recipient(ofRound: turn), owner != myId else { return nil }
        // The full name, so two people with the same first name aren't mixed up (29 Dec, Sarah).
        return names.name(owner)
    }
}

// MARK: - Loading

/// The title and a grid of grey months, where the real ones will be.
private struct TurnsSkeleton: View {
    let columns: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s12) {
                SkeletonBlock(width: 190, height: 28)
                SkeletonBlock(width: 230, height: 14)
                    .padding(.bottom, Space.s4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s8), count: columns),
                          spacing: Space.s8) {
                    ForEach(0..<9, id: \.self) { _ in SkeletonBlock(height: 90, cornerRadius: Radius.md) }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

// MARK: - One month

/// A month in the grid: mine, free, or whose it is. The whole tile is one button, for the one thing
/// that can be done with it.
private struct TurnTile: View {
    enum SwapState { case none, canRequest, canAsk, requested, accepted }

    let turn: Int
    let month: String
    let takenBy: String?
    let isSelected: Bool
    let isMine: Bool
    let lockedNote: String?
    let isOver: Bool
    let swapState: SwapState
    /// Nil: nothing to do here.
    let action: (() -> Void)?

    private var isFree: Bool { !isMine && takenBy == nil }

    private var state: (text: String, color: Color) {
        switch swapState {
        case .accepted: return ("Swap", Color.benah.success)
        case .requested: return ("Requested", Color.benah.info)
        case .none, .canRequest, .canAsk: break
        }
        if isSelected && !isMine { return ("Selected", Color.benah.brandNavy) }
        if isFree { return ("Free", Color.benah.success) }
        return (isMine ? "You" : takenBy ?? "", isMine ? Color.benah.jamiya : Color.benah.textSecondary)
    }

    private var icon: BenahIcon? {
        switch swapState {
        case .canRequest, .canAsk, .accepted: return .swap
        case .requested: return .close
        case .none: return isSelected ? .check : lockedNote != nil && !isOver ? .lock : isOver && action != nil ? .chevron : nil
        }
    }

    private var hint: String {
        switch swapState {
        case .canRequest: return "Asks \(takenBy ?? "them") to swap"
        case .canAsk: return "Asks \(takenBy ?? "them") for this month"
        case .accepted: return "\(takenBy ?? "They") accepted. Swaps with them"
        case .requested: return "Cancels your swap request"
        case .none: return action == nil ? "" : isOver ? "Opens this round" : "Chooses this turn"
        }
    }

    var body: some View {
        Button { action?() } label: { face }
            .buttonStyle(.plain)
            // Not .disabled: that greys out the whole schedule.
            .allowsHitTesting(action != nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Round \(turn), \(month)")
            .accessibilityValue(spokenState)
            .accessibilityHint(hint)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAddTraits(action == nil ? [] : .isButton)
    }

    private var spokenState: String {
        let who = isMine ? "Your turn" : takenBy.map { "Taken by \($0)" } ?? (isSelected ? "Selected" : "Free")
        return [who, swapState == .requested ? "Swap requested" : nil, lockedNote].compactMap(\.self).joined(separator: ", ")
    }

    private var face: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        return VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("Round \(turn)").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    Spacer(minLength: 0)
                    if let icon { BenahIconView(icon, size: 13).foregroundStyle(state.color) }
                }
                Text(month).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(state.text).benahFont(.captionStrong).foregroundStyle(state.color)
                    .padding(.top, Space.s4)
                if let lockedNote { Text(lockedNote).benahFont(.caption).foregroundStyle(Color.benah.textSecondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(Space.s12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isMine ? Color.benah.jamiyaTint : Color.benah.bgSurface, in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: isSelected || isMine || swapState == .accepted ? 2 : 1) }
            // Taken, and nothing to do with it: it steps back.
            .opacity(action == nil && !isMine && lockedNote == nil ? 0.6 : 1)
            .contentShape(shape)
    }

    private var border: Color {
        if swapState == .accepted { return Color.benah.success }
        if isMine { return Color.benah.jamiyaSolid }
        return isSelected ? Color.benah.brandNavy : Color.benah.borderDefault
    }
}

/// Grey until ready, but still tappable so the screen can say what's missing.
struct SoftDisabledButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .benahFont(.button)
            .foregroundStyle(isActive ? Color.benah.textOnBrand : Color.benah.textTertiary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(isActive ? Color.benah.brandNavySolid : Color.benah.bgSunken,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Rectangle())
    }
}
