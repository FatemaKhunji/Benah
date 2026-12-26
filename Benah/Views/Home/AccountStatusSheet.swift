// AccountStatusSheet.swift
// Task X3 (Sarah Aljannusani): opened from the "Your account is restricted" and "Your account
// is active again" notifications. Says what a restriction means, until when, and why.

import SwiftUI

struct AccountStatusSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    private var user: AppUser? { session.currentUser }
    /// The reason, read from restrictions/{uid}: only this member and admins can see it.
    @State private var note: String?
    /// Appeal: this member's open "Please review my restriction" request, if any.
    @State private var openAppeal: Report?
    @State private var showAppeal = false
    private var isLimited: Bool { user?.isLimited ?? false }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: Space.s12) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isLimited ? Color.benah.dangerTint : Color.benah.successTint)
                            .frame(width: 64, height: 64)
                            .overlay {
                                BenahIconView(isLimited ? .shield : .check, size: 28)
                                    .foregroundStyle(isLimited ? Color.benah.danger : Color.benah.success)
                            }
                        Text(isLimited ? "Your account is restricted" : "Your account is active")
                            .benahFont(.title2)
                            .foregroundStyle(Color.benah.textPrimary)
                            .multilineTextAlignment(.center)
                        Text(untilText)
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.s8)
                    .accessibilityElement(children: .combine)
                }

                if isLimited {
                    if let note, !note.isEmpty {
                        Section("Reason") { Text(note) }
                    }
                    Section("You can still") {
                        Label("See your current groups", systemImage: "eye")
                        Label("Pay what you owe", systemImage: "creditcard")
                    }
                    Section {
                        Label("Create a new Jam'iya, Lammah or Qattah", systemImage: "plus.circle")
                        Label("Join a group with a code", systemImage: "number")
                    } header: {
                        Text("You can't")
                    }
                    Section {
                        if let openAppeal {
                            Label("Review requested \(openAppeal.createdAt.formatted(.relative(presentation: .named)))",
                                  systemImage: "clock")
                                .foregroundStyle(Color.benah.textSecondary)
                        } else {
                            Button { showAppeal = true } label: {
                                Label("Ask for a review", systemImage: "arrow.uturn.backward.circle")
                            }
                        }
                    } footer: {
                        Text(openAppeal == nil
                             ? "Think this is a mistake? Tell a Benah administrator why, and they'll look at it again."
                             : "A Benah administrator will look at it and tell you by a notification.")
                    }
                } else {
                    Section {
                        Text("You can create and join groups again.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showAppeal) {
            AppealSheet { text in await sendAppeal(text) }
        }
        // The restriction may have changed since sign-in: show (and use) the saved state.
        .task {
            await session.refreshProfile()
            if isLimited, let id = user?.id {
                note = await AdminService.restrictionNote(for: id, store: session.store)
                let mine = (try? await session.store.list(Report.self, in: FirestorePath.reports,
                                                          whereField: "reporterId", equals: id)) ?? []
                openAppeal = mine.filter { $0.isAppeal && $0.status == .open }.max { $0.createdAt < $1.createdAt }
            }
        }
    }

    /// Saves the appeal as a report about this member (admins see it under Appeals).
    private func sendAppeal(_ text: String) async -> Bool {
        guard let user else { return false }
        let report = Report(id: session.store.newId(), reporterId: user.id, reporterName: user.fullName,
                            module: nil, groupId: nil, groupName: nil,
                            aboutUserId: user.id, aboutName: user.fullName,
                            reason: ReportReason.appeal,
                            details: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500)))
        do {
            try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            openAppeal = report
            return true
        } catch {
            return false
        }
    }

    private var untilText: String {
        guard isLimited else { return "Nothing is restricted." }
        guard let until = user?.restrictedUntil else { return "Until a Benah administrator lifts it." }
        return "Until \(until.formatted(.dateTime.weekday(.wide).day().month(.wide))). It ends by itself."
    }
}

/// "Ask for a review": why the restriction should be looked at again.
struct AppealSheet: View {
    let onSend: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSending = false
    @State private var failed = false

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. I paid, here's what happened…", text: $text, axis: .vertical)
                        .lineLimit(4...8)
                } header: {
                    Text("Why should it be looked at again?")
                } footer: {
                    Text(failed ? "Couldn't send. Check the connection and try again."
                                : "A Benah administrator reads it and tells you what they decided.")
                }
            }
            .navigationTitle("Ask for a review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? "Sending…" : "Send") {
                        Task {
                            isSending = true
                            let sent = await onSend(trimmed)
                            isSending = false
                            if sent { dismiss() } else { failed = true }
                        }
                    }
                    .disabled(trimmed.isEmpty || isSending)
                }
            }
        }
    }
}
