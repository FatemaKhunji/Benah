// LammahInviteSheet.swift
// Task: L2 · Invite more people
//
// Host only: invites more people to a Lammah that is still collecting days, with the same
// contact picker as when it was created. Each one gets an invitation and picks their days.

import SwiftUI

struct LammahInviteSheet: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selected: Set<String> = []
    @State private var isSending = false

    /// The host doesn't count towards the invite limit.
    private var placesLeft: Int { max(0, LammahRules.maxInvites - (lammah.participantIds.count - 1)) }
    private var shareText: String {
        "Join my Lammah \"\(lammah.title)\" on Benah: download the app, open the Lammah tab, tap + then Join with a code, and enter \(lammah.joinCode)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    // Here and not in the navigation bar, which cuts a long name.
                    Text(lammah.title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textSecondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Invite more people")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: Space.s8)
                        Text("\(selected.count) picked")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    PeoplePicker(selected: $selected, module: .lammah, alreadyIn: lammah.participantIds, placesLeft: placesLeft,
                                 shareText: shareText, fullNames: true)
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
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending { ProgressView().tint(Color.benah.textOnBrand) }
                        else { Text(selected.count > 1 ? "Send \(selected.count) invitations" : "Send invitation") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(selected.isEmpty || isSending)
                }
            }
        }
        .toastHost()
    }

    private func send() async {
        guard let me = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        do {
            let count = try await LammahService(store: session.store, me: me).invite(Array(selected), to: lammah.id)
            toasts.show("\(count) \(count == 1 ? "invitation" : "invitations") sent.",
                        tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
