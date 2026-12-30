// GiveTurnSheet.swift
// Turns & swaps: someone without a turn asked for my month and I agree. I pick the free month I
// take instead, and both change together.

import SwiftUI

struct GiveTurnSheet: View {
    /// Live: the free months follow what the others pick.
    let jamiya: Jamiya
    let request: SwapRequest

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var picked: Int?
    @State private var isWorking = false
    @State private var problem: String?
    /// Taken a moment ago, before the live copy knows.
    @State private var gone: Set<Int> = []

    private var asker: String { MemberNames.shared.firstName(request.fromUserId) }
    private var month: String { request.toRound.map { jamiya.shortMonth(ofRound: $0) } ?? "" }
    private var free: [Int] { jamiya.freeTurns.filter { !gone.contains($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Pick your new month")
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(asker) gets \(month), and you get the month you pick.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s8), count: typeSize.isAccessibilitySize ? 1 : 3),
                          spacing: Space.s8) {
                    ForEach(free, id: \.self) { choice($0) }
                }
                if let problem {
                    Text(problem).benahFont(.captionStrong).foregroundStyle(Color.benah.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Space.s20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(isWorking)
        // Always on screen, also with 24 months.
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    guard !isWorking, let picked else { return } // once, however fast the taps
                    isWorking = true
                    Task { await give(taking: picked) }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(picked.map { "Give \(month) and take \(jamiya.shortMonth(ofRound: $0))" } ?? "Pick a month") }
                }
                .buttonStyle(SoftDisabledButtonStyle(isActive: picked != nil))
                .disabled(picked == nil || isWorking)
                .needsConnection()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.benah(.tertiary))
                    .disabled(isWorking)
            }
        }
        .benahScreenBackground()
        .presentationDetents(free.count > 9 ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isWorking)
        .onChange(of: jamiya) { checkStillPossible() }
    }

    private func choice(_ turn: Int) -> some View {
        let isPicked = picked == turn
        let shape = RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        return Button {
            picked = turn
            problem = nil
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Round \(turn)").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                Text(jamiya.shortMonth(ofRound: turn)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isPicked ? Color.benah.brandNavyTint : Color.benah.bgSurface, in: shape)
            .overlay { shape.strokeBorder(isPicked ? Color.benah.brandNavy : Color.benah.borderDefault, lineWidth: isPicked ? 2 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }

    /// The turns changed while this was open. (The card behind goes away by itself.)
    private func checkStillPossible() {
        guard !isWorking else { return }
        if !request.isStillValid(in: jamiya) {
            dismiss()
        } else if let turn = picked, !free.contains(turn) {
            justTaken(turn)
        }
    }

    private func justTaken(_ turn: Int) {
        gone.insert(turn)
        picked = nil
        problem = "\(jamiya.shortMonth(ofRound: turn)) was just taken. Pick another month."
    }

    private func give(taking turn: Int) async {
        guard let me = session.currentUser else { isWorking = false; return }
        do {
            _ = try await JamiyaService(store: session.store, me: me).giveTurn(for: request, taking: turn, in: jamiya.id)
            dismiss()
            toasts.show("\(jamiya.shortMonth(ofRound: turn)) is yours now. \(asker) has \(month).", tone: .success, reduceMotion: reduceMotion)
        } catch {
            isWorking = false
            switch error as? JamiyaError {
            case .turnTaken: justTaken(turn)
            case .requestClosed, .swapNotPossible:
                dismiss()
                toasts.show("\(asker)'s request isn't open any more. Your turn stays the same.", tone: .info, reduceMotion: reduceMotion)
            default: problem = error.localizedDescription
            }
        }
    }
}
