// SwapViews.swift
// Swapping turns while the Jam'iya runs, in three simple steps:
//   1. SwapMyTurnSheet     ask anyone earlier / later. (One member: Swap on their row, ChooseTurnView.)
//   2. SwapBanners         the other members see a small card with Accept / Decline.
//                          A request to one member swaps as soon as they accept.
//   3. ChooseWhoToSwapView for "anyone earlier / later": the asker picks one of the members
//                          who accepted. Nothing swaps until they tap Swap.
// Everything lives on one screen: ⋯ → Turns & swaps (ChooseTurnView).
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

    /// Something in Turns & swaps needs me: a request to answer, or people who accepted mine.
    /// Only requests that can still go through (both turns unchanged), so the dot never sticks.
    func needsMe(_ myId: String?, in jamiya: Jamiya) -> Bool {
        incoming(to: myId).contains { $0.isStillValid(in: jamiya) }
            || (pendingOutgoing(from: myId).map {
                $0.kind == .group && !($0.acceptedIds ?? []).isEmpty && $0.isStillValid(in: jamiya)
            } ?? false)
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

// MARK: - Banners (shown on the round screen, the waiting room and the schedule)

/// Requests waiting for my answer (Accept / Decline right on the card), "choose who to swap
/// with" when members accepted my request to anyone, and "you weren't chosen" notes.
struct SwapBanners: View {
    let jamiya: Jamiya
    let swaps: [SwapRequest]
    let myId: String?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var working: String?
    /// The request I'm about to accept: says what changes first.
    @State private var confirming: String?
    /// Someone without a turn asks for mine: I pick my new month first.
    @State private var giving: SwapRequest?

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        // Members who accepted my request to anyone get a green Swap on their row (Turns & swaps).
        // Only requests that can still be accepted (both turns unchanged since they were sent).
        ForEach(swaps.incoming(to: myId).filter { $0.isStillValid(in: jamiya) }) { request in
            incomingCard(request)
        }
        .sheet(item: $giving) { GiveTurnSheet(jamiya: jamiya, request: $0) }
        ForEach(swaps.notChosen(for: myId)) { request in
            NoticeCard(icon: .info,
                       title: "\(names.firstName(request.fromUserId)) swapped with someone else",
                       message: "Your turn stays the same.",
                       tone: .info)
        }
    }

    private func bannerRow(title: String, detail: String) -> some View {
        HStack(spacing: Space.s12) {
            BenahIconView(.swap, size: 20)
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
        .benahCard()
    }

    /// "Sara wants to swap · Round 2 · Feb 2027 → Round 3 · Mar 2027", the note, Accept · Decline.
    private func incomingCard(_ request: SwapRequest) -> some View {
        let asker = names.firstName(request.fromUserId)
        let mine = myId.flatMap { jamiya.turns[$0] }
        let theirs = jamiya.turns[request.fromUserId]
        let isWorking = working == request.id
        return VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                BenahIconView(.swap, size: 20)
                    .foregroundStyle(Color.benah.jamiya)
                    .frame(width: 40, height: 40)
                    .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.asksForTurn ? "\(asker) asks for your turn" : "\(asker) wants to swap").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    if let mine, request.asksForTurn {
                        Text(jamiya.roundText(mine)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    } else if let mine, let theirs {
                        Text("\(jamiya.roundText(mine))  →  \(jamiya.roundText(theirs))")
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if let message = request.message, !message.isEmpty {
                Text("“\(message)”")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if request.kind == .group {
                Text("\(asker) chooses from everyone who accepts.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            if request.asksForTurn {
                Text("If you agree, you pick another free month.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            HStack(spacing: Space.s8) {
                Button("Decline") { Task { await answer(request, accept: false) } }
                    .buttonStyle(.benah(.destructive))
                    .needsConnection()
                Button(request.asksForTurn ? "Agree" : "Accept") { if request.asksForTurn { giving = request } else { confirming = request.id } }
                    .buttonStyle(.benah(.primary))
                    .needsConnection()
            }
            .disabled(isWorking)
        }
        .benahCard()
        .accessibilityElement(children: .contain)
        .alert(request.kind == .direct ? "Swap with \(asker)?" : "Offer to swap with \(asker)?",
               isPresented: Binding(get: { confirming == request.id }, set: { if !$0 { confirming = nil } })) {
            Button(request.kind == .direct ? "Swap" : "Offer") { Task { await answer(request, accept: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let mine, let theirs {
                Text(jamiya.swapChange(from: mine, to: theirs, chooses: request.kind == .group ? asker : nil))
            }
        }
    }

    private func answer(_ request: SwapRequest, accept: Bool) async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        working = request.id
        defer { working = nil }
        do {
            try await service.respond(to: request, accept: accept, in: jamiya.id)
            let asker = names.firstName(request.fromUserId)
            if !accept {
                toasts.show("Declined. Your turn stays the same.", tone: .info, reduceMotion: reduceMotion)
            } else if request.kind == .direct {
                toasts.show("Turns swapped with \(asker)", tone: .success, reduceMotion: reduceMotion)
            } else {
                toasts.show("Accepted. \(asker) will choose who to swap with.", tone: .success, reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - 1 · Swap my turn (sheet)

struct SwapMyTurnSheet: View {
    let jamiya: Jamiya
    let swaps: [SwapRequest]

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Target: Hashable { case earlier, later }

    @State private var target: Target?
    @State private var message = ""
    @State private var isSending = false
    /// Sent from this sheet: keep the form while it closes (no "already asked" flash).
    @State private var didSend = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }
    private var myTurn: Int? { myId.flatMap { jamiya.turns[$0] } }
    private var earlier: [String] { myId.map { jamiya.swapCandidates(for: $0, later: false) } ?? [] }
    private var later: [String] { myId.map { jamiya.swapCandidates(for: $0, later: true) } ?? [] }
    private var pending: SwapRequest? {
        swaps.first { $0.fromUserId == myId && $0.status == .pending && $0.isStillValid(in: jamiya) }
    }
    private var alreadyAsked: Bool { pending != nil && !isSending && !didSend }
    private var canSwap: Bool { myTurn.map { jamiya.canSwap(round: $0) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Swap my turn").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                if let myTurn {
                    Text(jamiya.roundText(myTurn))
                        .benahFont(.bodyMStrong).foregroundStyle(Color.benah.jamiya)
                }
            }

            if alreadyAsked {
                NoticeCard(icon: .info, title: "You already asked for a swap",
                           message: "Cancel it under ⋯ → Turns & swaps to ask again.", tone: .info)
                Spacer(minLength: 0)
            } else if !canSwap {
                NoticeCard(icon: .info, title: "Your turn can't be swapped",
                           message: "It has already been paid out.", tone: .info)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.s8) {
                        option(.earlier, title: "Anyone earlier", detail: anyoneDetail(earlier), enabled: !earlier.isEmpty)
                        option(.later, title: "Anyone later", detail: anyoneDetail(later), enabled: !later.isEmpty)

                        BenahTextArea(label: "Note (optional)", text: $message,
                                      placeholder: "e.g. I'd prefer a later month", maxLength: 140,
                                      showsCounter: false)
                            .padding(.top, Space.s8)
                    }
                }
                .scrollDismissesKeyboard(.interactively)

                Button {
                    // Block right away: a Task starts a moment later, and quick taps used to
                    // send the same request several times.
                    guard !isSending, !didSend else { return }
                    isSending = true
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Color.benah.textOnBrand) } else { Text(sendTitle) }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: target != nil))
                .disabled(target == nil || isSending)
                .needsConnection()
            }
        }
        .padding(Space.s20)
        .benahScreenBackground()
        // Only a message: half height is enough.
        .presentationDetents(alreadyAsked || !canSwap ? [.medium, .large] : [.large])
        .presentationDragIndicator(.visible)
    }

    private var sendTitle: String {
        switch target {
        case .earlier: "Ask \(earlier.count) member\(earlier.count == 1 ? "" : "s")"
        case .later: "Ask \(later.count) member\(later.count == 1 ? "" : "s")"
        case nil: "Send"
        }
    }

    private func anyoneDetail(_ ids: [String]) -> String {
        ids.isEmpty ? "Nobody to ask" : "\(ids.count) can accept · you choose who"
    }

    private func option(_ value: Target, title: String, detail: String, enabled: Bool) -> some View {
        let isSelected = target == value
        return Button { target = value } label: {
            HStack(spacing: Space.s12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer()
                RadioView(isSelected: isSelected)
            }
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s12)
            .background(isSelected ? Color.benah.jamiyaTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.jamiyaSolid : Color.benah.borderDefault, lineWidth: isSelected ? 1.5 : 1)
            }
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func send() async {
        guard let target, let me = session.currentUser else { isSending = false; return }
        let note = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let service = JamiyaService(store: session.store, me: me)
        isSending = true
        defer { isSending = false }
        do {
            let wantsLater = target == .later
            try await service.requestGroupSwap(in: jamiya, wantsLater: wantsLater, message: note, existing: swaps)
            let asked = (wantsLater ? later : earlier).count
            toasts.show("Asked \(asked) member\(asked == 1 ? "" : "s"). You'll choose from who accepts.",
                        tone: .success, reduceMotion: reduceMotion)
            didSend = true
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - Cancel my request to anyone (under the list in Turns & swaps)

struct CancelSwapLink: View {
    let jamiyaId: String
    let request: SwapRequest

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirm = false

    var body: some View {
        let accepted = request.acceptedIds?.count ?? 0
        VStack(spacing: Space.s4) {
            Text(accepted == 0
                 ? "You asked anyone \(request.wantsLater == false ? "earlier" : "later") · no answers yet"
                 : "Tap the green Swap on the member you want")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
            Button { confirm = true } label: {
                Text("Cancel my request")
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.danger)
                    .frame(minHeight: 36)
                    .largeTapArea()
            }
            .needsConnection()
        }
        .frame(maxWidth: .infinity)
        .alert("Cancel your swap request?", isPresented: $confirm) {
            Button("Cancel request", role: .destructive) { Task { await cancel() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Nobody will be able to accept it any more.")
        }
    }

    private func cancel() async {
        guard let me = session.currentUser else { return }
        do {
            try await JamiyaService(store: session.store, me: me).cancel(request, in: jamiyaId)
            toasts.show("Swap request cancelled", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - My latest request (bottom of Turns & swaps)

/// Status of the swap I asked for, with Cancel while it's pending.
/// A pending request to one person is shown on that person's turn row instead.
struct OutgoingSwapCard: View {
    let jamiya: Jamiya
    let request: SwapRequest
    let myId: String?

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmCancel = false

    private var names: MemberNames { MemberNames.shared }

    var body: some View {
        let myTurn = myId.flatMap { jamiya.turns[$0] }
        Group {
            switch (request.kind, request.status) {
            case (.direct, .declined) where request.asksForTurn:
                // Over once I have a turn.
                if myTurn == nil {
                    NoticeCard(icon: .info, title: "\(names.firstName(request.toUserIds.first ?? "")) declined",
                               message: "Pick a free month, or ask someone else.", tone: .warning)
                }
            case (.direct, .accepted) where request.asksForTurn:
                NoticeCard(icon: .check, title: "\(names.firstName(request.toUserIds.first ?? "")) gave you their turn",
                           message: "Your turn is now \(myTurn.map { jamiya.roundText($0) } ?? "updated").", tone: .success)
            case (.direct, .declined):
                NoticeCard(icon: .info, title: "\(names.firstName(request.toUserIds.first ?? "")) declined",
                           message: "Your turn stays \(myTurn.map { jamiya.roundText($0) } ?? "the same").", tone: .warning)
            case (_, .accepted):
                NoticeCard(icon: .check,
                           title: "Swapped with \(names.firstName(request.kind == .direct ? (request.toUserIds.first ?? "") : (request.acceptedBy ?? "")))",
                           message: "Your turn is now \(myTurn.map { jamiya.roundText($0) } ?? "updated").",
                           tone: .success)
            default:
                EmptyView()
            }
        }
        .alert("Cancel your swap request?", isPresented: $confirmCancel) {
            Button("Cancel request", role: .destructive) { Task { await cancel() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("Nobody will be able to accept it any more.")
        }
    }

    private func statusCard(title: String, detail: String, badge: String, tone: BadgeTone) -> some View {
        HStack(alignment: .center, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text(detail).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            VStack(alignment: .trailing, spacing: Space.s8) {
                StatusBadge(badge, tone: tone)
                Button("Cancel") { confirmCancel = true }
                    .benahFont(.labelM)
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .benahCard()
    }

    private func cancel() async {
        guard let me = session.currentUser else { return }
        do {
            try await JamiyaService(store: session.store, me: me).cancel(request, in: jamiya.id)
            toasts.show("Swap request cancelled", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - 3 · Choose who to swap with (asked anyone earlier / later)

struct ChooseWhoToSwapView: View {
    let jamiyaId: String
    let request: SwapRequest

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var jamiya: Jamiya?
    @State private var selected: String?
    @State private var isWorking = false

    private var names: MemberNames { MemberNames.shared }
    private var accepted: [String] { request.acceptedIds ?? [] }
    private var notReplied: [String] { request.toUserIds.filter { !request.hasAnswered($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text("Nothing changes until you tap Swap.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                ForEach(accepted, id: \.self) { uid in
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: names.name(uid).initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(names.name(uid)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Text(roundLabel(uid)).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        Button("Swap") { selected = uid }
                            .benahFont(.labelM)
                            .lineLimit(1).fixedSize()
                            .foregroundStyle(Color.benah.textOnBrand)
                            .padding(.horizontal, Space.s16)
                            .padding(.vertical, Space.s8)
                            .background(Color.benah.jamiyaSolid, in: Capsule())
                            .disabled(isWorking)
                            .needsConnection()
                    }
                    .benahCard()
                }
                if !notReplied.isEmpty {
                    Text("\(names.list(notReplied, firstNamesOnly: true)) \(notReplied.count == 1 ? "hasn't" : "haven't") replied yet.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Choose who to swap with")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Swap with \(selected.map { names.firstName($0) } ?? "")?",
               isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            Button("Swap") { Task { await swap() } }
            Button("Cancel", role: .cancel) { selected = nil }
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
        guard let jamiya, let selected, let theirs = jamiya.turns[selected] else { return "Your turns will be swapped." }
        return "You'll get \(jamiya.roundInText(theirs)). The others who accepted keep their turns."
    }

    private func swap() async {
        guard let chosen = selected, let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false; selected = nil }
        do {
            try await JamiyaService(store: session.store, me: me).completeGroupSwap(request, with: chosen, in: jamiyaId)
            toasts.show("You swapped with \(names.firstName(chosen))", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
