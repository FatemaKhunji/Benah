// RestrictedBanner.swift
// Task X3 (Sarah Aljannusani): the same short note at the top of the Jam'iya, Lammah and
// Qattah tabs while an administrator has restricted this account, so a greyed-out + always
// comes with the reason. "Details" opens AccountStatusSheet. Shows nothing otherwise.

import SwiftUI

struct RestrictedBanner: View {
    @Environment(AppSession.self) private var session
    @State private var showDetails = false

    var body: some View {
        if let user = session.currentUser, user.isLimited {
            Button { showDetails = true } label: {
                HStack(alignment: .top, spacing: Space.s12) {
                    BenahIconView(.shield, size: 18)
                        .foregroundStyle(Color.benah.danger)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your account is restricted")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(Self.detail(for: user))
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: Space.s8)
                    Text("Details")
                        .benahFont(.labelM)
                        .foregroundStyle(Color.benah.brandNavy)
                }
                .padding(Space.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.dangerTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows what the restriction means")
            .sheet(isPresented: $showDetails) { AccountStatusSheet() }
        }
    }

    static func detail(for user: AppUser) -> String {
        let until = user.restrictedUntil.map {
            "until \($0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
        } ?? "until an administrator lifts it"
        return "You can't create or join groups \(until). Your current groups work as usual."
    }
}
