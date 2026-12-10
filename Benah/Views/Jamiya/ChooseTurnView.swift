// ChooseTurnView.swift
// Figma: ChooseYourTurn_FatimaAhmed_202407451, ChooseATurnFirst_FatimaAhmed_202407451,
//        Waiting-TurnConfirmedHost_FatimaAlrafaei_202406461
// Task: J4 · Choose turns & start
//
// A member picks which month they receive the pot. Each turn can be taken by
// one member only. The list updates live: if someone else takes a turn while
// you are looking, it switches to "Taken".

import SwiftUI

struct ChooseTurnView: View {
    let jamiyaId: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var jamiya: Jamiya?
    @State private var selectedTurn: Int?
    @State private var isSaving = false
    @State private var swaps: [SwapRequest] = []
    /// The occupied turn the member is asking to swap into (confirmation sheet).
    @State private var swapTarget: Int?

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
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .benahScreenBackground()
        .navigationTitle(jamiya?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .task { await listen() }
        .task { await listenSwaps() }
        .sheet(item: Binding(get: { swapTarget.map(SwapTarget.init) }, set: { swapTarget = $0?.turn })) { target in
            if let jamiya { swapSheet(target.turn, in: jamiya) }
        }
    }

    private struct SwapTarget: Identifiable { let turn: Int; var id: Int { turn } }

    /// My pending, still-valid request (one at a time).
    private func myPendingRequest(in jamiya: Jamiya) -> SwapRequest? {
        swaps.first { $0.fromUserId == myId && $0.isStillValid(in: jamiya) }
    }

    private func swapState(_ turn: Int, in jamiya: Jamiya) -> TurnRow.SwapState {
        guard let myId, jamiya.turns[myId] != nil, takenByName(turn, in: jamiya) != nil,
              jamiya.canSwap(round: turn) else { return .none }
        // They already asked me: answer their request instead (shown in the waiting room).
        if let owner = jamiya.recipient(ofRound: turn),
           swaps.contains(where: { $0.fromUserId == owner && $0.toUserIds.contains(myId) && $0.isStillValid(in: jamiya) }) {
            return .none
        }
        if let pending = myPendingRequest(in: jamiya) {
            return pending.toRound == turn ? .requested : .none
        }
        return .canRequest
    }

    // MARK: - Layout

    private func content(_ jamiya: Jamiya) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text("Choose your turn")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text("Pick when you would like to receive the \(jamiya.payout.formatted()) payout. Each turn can be chosen by one member only.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .padding(.bottom, Space.s4)

                if let myId, jamiya.turns[myId] != nil, !jamiya.allowsDirectTurnChange() {
                    NoticeCard(icon: .info, title: "The rotation is starting",
                               message: "Turns can't be changed directly any more. You can still ask another member to swap.",
                               tone: .info)
                }

                ForEach(jamiya.allRounds, id: \.self) { turn in
                    TurnRow(turn: turn,
                            month: jamiya.shortMonth(ofRound: turn),
                            takenBy: takenByName(turn, in: jamiya),
                            isSelected: selectedTurn == turn,
                            isLocked: !canPickFreeTurn(turn, in: jamiya),
                            swapState: swapState(turn, in: jamiya),
                            onRequestSwap: { swapTarget = turn },
                            onCancelSwap: { Task { await cancelMyRequest() } }) {
                        selectedTurn = turn
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                HStack {
                    Text("Your choice")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    Text(selectedTurn.map { "Turn \($0) · \(jamiya.shortMonth(ofRound: $0))" } ?? "None selected")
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
                .buttonStyle(SoftDisabledButtonStyle(isActive: selectedTurn != nil))
                .disabled(isSaving)
            }
        }
    }

    /// A free turn can be picked if I have none yet, or while direct changes are still open.
    private func canPickFreeTurn(_ turn: Int, in jamiya: Jamiya) -> Bool {
        guard let myId, let mine = jamiya.turns[myId], mine != turn else { return true }
        return jamiya.allowsDirectTurnChange()
    }

    // MARK: - Swap request sheet

    private func swapSheet(_ turn: Int, in jamiya: Jamiya) -> some View {
        let owner = jamiya.recipient(ofRound: turn) ?? ""
        let mine = myId.flatMap { jamiya.turns[$0] } ?? 0
        let ownerName = names.firstName(owner)
        return VStack(alignment: .leading, spacing: Space.s16) {
            Text("Ask \(ownerName) to swap?")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Now").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
                InfoRow(label: "You", value: payoutText(mine, in: jamiya))
                InfoRow(label: ownerName, value: payoutText(turn, in: jamiya))
                Divider().overlay(Color.benah.borderDefault)
                Text("If \(ownerName) accepts").benahFont(.overline).foregroundStyle(Color.benah.textSecondary)
                InfoRow(label: "You", value: payoutText(turn, in: jamiya))
                InfoRow(label: ownerName, value: payoutText(mine, in: jamiya))
            }
            .benahCard()
            Text("Payment days and amounts stay the same for everyone. Until \(ownerName) answers, both turns stay as they are.")
                .fixedSize(horizontal: false, vertical: true)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Button {
                Task { await requestSwap(turn) }
            } label: {
                if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Send swap request") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isSaving)
            Button("Cancel") { swapTarget = nil }
                .buttonStyle(.benah(.tertiary))
        }
        .padding(Space.s20)
        .presentationDetents([.medium, .large])
        .benahScreenBackground()
    }

    /// "Turn 3 · payout Sun, 10 Jan"
    private func payoutText(_ turn: Int, in jamiya: Jamiya) -> String {
        "Turn \(turn) · payout \(jamiya.date(ofRound: turn).benahShortDay)"
    }

    private func requestSwap(_ turn: Int) async {
        guard let service else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let request = try await service.requestTurnSwap(turn, in: jamiyaId)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            swapTarget = nil
            let owner = request.toUserIds.first.map { names.firstName($0) } ?? "They"
            toasts.show("Swap request sent. \(owner) can accept or decline.", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func cancelMyRequest() async {
        guard let service, let jamiya, let request = myPendingRequest(in: jamiya) else { return }
        do {
            try await service.cancel(request, in: jamiyaId)
            toasts.show("Swap request cancelled. Both turns stay the same.", tone: .info, reduceMotion: reduceMotion)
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
                if jamiya == nil, let myId, let current = latest.turns[myId] {
                    selectedTurn = current // changing an existing turn: start from it
                }
                jamiya = latest
                await names.load(latest.memberIds, from: session.store)
                if let selected = selectedTurn, takenByName(selected, in: latest) != nil {
                    selectedTurn = nil
                    toasts.show("Turn \(selected) was just taken. Pick another.", tone: .info, reduceMotion: reduceMotion)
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
            toasts.show("Turn \(turn) confirmed. Your name now appears on turn \(turn).",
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
        return names.name(owner)
    }
}

// MARK: - Turn row

private struct TurnRow: View {
    enum SwapState { case none, canRequest, requested }

    let turn: Int
    let month: String
    let takenBy: String?
    let isSelected: Bool
    var isLocked: Bool = false
    var swapState: SwapState = .none
    var onRequestSwap: () -> Void = {}
    var onCancelSwap: () -> Void = {}
    let onSelect: () -> Void

    private var isTaken: Bool { takenBy != nil }

    var body: some View {
        HStack(spacing: Space.s8) {
            // Picking a free turn (the whole row).
            Button(action: { if !isTaken && !isLocked { onSelect() } }) {
                HStack(spacing: Space.s12) {
                    Text("\(turn)")
                        .benahFont(.title3)
                        .foregroundStyle(isTaken ? Color.benah.textTertiary : Color.benah.jamiya)
                        .frame(width: 40, height: 40)
                        .background(isTaken ? Color.benah.bgSunken : Color.benah.jamiyaTint, in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Turn \(turn) · \(month)")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(isTaken ? Color.benah.textSecondary : Color.benah.textPrimary)
                        if let takenBy {
                            HStack(spacing: Space.s4) {
                                BenahIconView(.lock, size: 13)
                                Text("Taken · \(takenBy)").benahFont(.caption)
                            }
                            .foregroundStyle(Color.benah.textSecondary)
                        } else {
                            Text("Available")
                                .benahFont(.captionStrong)
                                .foregroundStyle(Color.benah.success)
                        }
                    }

                    Spacer(minLength: Space.s8)

                    if !isTaken && !isLocked { RadioView(isSelected: isSelected) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isTaken || isLocked)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Turn \(turn), \(month)")
            .accessibilityValue(takenBy.map { "Taken by \($0)" } ?? (isSelected ? "Selected" : "Available"))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            // Asking the member who holds it to swap (separate buttons, not inside the row's).
            switch swapState {
            case .none: EmptyView()
            case .canRequest:
                Button("Request swap", action: onRequestSwap)
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.brandNavy)
                    .padding(.horizontal, Space.s12)
                    .frame(minHeight: 36)
                    .background(Color.benah.brandNavyTint, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityLabel("Request swap for turn \(turn)")
            case .requested:
                VStack(alignment: .trailing, spacing: Space.s4) {
                    StatusBadge("Requested", tone: .info)
                    Button("Cancel", action: onCancelSwap)
                        .benahFont(.captionStrong)
                        .foregroundStyle(Color.benah.danger)
                        .frame(minHeight: 28)
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel swap request for turn \(turn)")
                }
            }
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(isSelected ? Color.benah.brandNavy : Color.benah.borderDefault,
                              lineWidth: isSelected ? 2 : 1)
        }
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
