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

                ForEach(jamiya.allRounds, id: \.self) { turn in
                    TurnRow(turn: turn,
                            month: jamiya.shortMonth(ofRound: turn),
                            takenBy: takenByName(turn, in: jamiya),
                            isSelected: selectedTurn == turn) {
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
    let turn: Int
    let month: String
    let takenBy: String?
    let isSelected: Bool
    let onSelect: () -> Void

    private var isTaken: Bool { takenBy != nil }

    var body: some View {
        Button(action: onSelect) {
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

                if !isTaken { RadioView(isSelected: isSelected) }
            }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.brandNavy : Color.benah.borderDefault,
                                  lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isTaken)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Turn \(turn), \(month)")
        .accessibilityValue(takenBy.map { "Taken by \($0)" } ?? (isSelected ? "Selected" : "Available"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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

#Preview {
    NavigationStack {
        ChooseTurnView(jamiyaId: SampleData.officeCircle.id)
    }
    .toastHost()
    .environment(AppSession.preview)
    .environment(ToastCenter())
}
