// GroupMenu.swift
// Task G1 (Ghufran Shehab): the "⋯" menu on any group (Jam'iya, Lammah, Qattah).
// Mute / Unmute, Share invite, Leave.

import SwiftUI

struct GroupMenu: View {
    let groupId: String
    let groupName: String
    /// Text to share, e.g. the join code. nil = no Share item.
    var shareText: String? = nil
    /// What Leave does. nil = no Leave item (e.g. for the host).
    var onLeave: (() async -> Void)? = nil
    /// Which module the group is in, saved with a report.
    var module: Module? = nil
    /// Jam'iya waiting room: opens Change my turn. nil = no item.
    var onChangeTurn: (() -> Void)? = nil
    /// Running Jam'iya: opens the payout schedule and swaps. nil = no item.
    var onSchedule: (() -> Void)? = nil

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @State private var confirmLeave = false
    @State private var showReport = false

    private var isMuted: Bool {
        session.currentUser?.hasMuted(groupId) ?? false
    }

    var body: some View {
        Menu {
            Button {
                Task { await toggleMute() }
            } label: {
                if isMuted {
                    Label("Unmute", systemImage: "bell")
                } else {
                    Label("Mute", systemImage: "bell.slash")
                }
            }
            if let shareText {
                ShareLink(item: shareText) {
                    Label("Share invite", systemImage: "square.and.arrow.up")
                }
            }
            if let onSchedule {
                Button(action: onSchedule) {
                    Label("Payout schedule & swaps", systemImage: "calendar")
                }
            }
            if let onChangeTurn {
                Button(action: onChangeTurn) {
                    Label("Change my turn", systemImage: "arrow.left.arrow.right")
                }
            }
            Button {
                showReport = true
            } label: {
                Label("Report a problem", systemImage: "exclamationmark.bubble")
            }
            if onLeave != nil {
                Divider()
                Button(role: .destructive) {
                    confirmLeave = true
                } label: {
                    Label("Leave", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } label: {
            BenahIconView(.more, size: 18)
        }
        .accessibilityLabel("Group options")
        .sheet(isPresented: $showReport) {
            ReportProblemView(groupId: groupId, groupName: groupName, module: module)
        }
        .alert("Leave \(groupName)?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive) {
                Task { await onLeave?() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't see this group or get its updates any more.")
        }
    }

    /// Adds or removes this group in the user's muted list, saved on their profile.
    private func toggleMute() async {
        guard var user = session.currentUser else { return }
        var muted = Set(user.mutedGroupIds ?? [])
        if muted.contains(groupId) {
            muted.remove(groupId)
        } else {
            muted.insert(groupId)
        }
        user.mutedGroupIds = muted.sorted()
        do {
            try await session.saveProfile(user)
            toasts.show(isMuted ? "\(groupName) muted" : "\(groupName) unmuted")
        } catch {
            toasts.show("Couldn't save. Try again.", tone: .danger)
        }
    }
}
