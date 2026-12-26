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
                    } footer: {
                        Text("Think this is a mistake? Use \"Report a problem\" in one of your groups and a Benah administrator will look at it.")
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
        // The restriction may have changed since sign-in: show (and use) the saved state.
        .task {
            await session.refreshProfile()
            if isLimited, let id = user?.id {
                note = await AdminService.restrictionNote(for: id, store: session.store)
            }
        }
    }

    private var untilText: String {
        guard isLimited else { return "Nothing is restricted." }
        guard let until = user?.restrictedUntil else { return "Until a Benah administrator lifts it." }
        return "Until \(until.formatted(.dateTime.weekday(.wide).day().month(.wide))). It ends by itself."
    }
}
