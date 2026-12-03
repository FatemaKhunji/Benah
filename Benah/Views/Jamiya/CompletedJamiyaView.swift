// CompletedJamiyaView.swift
// Figma: CompletedJamiya_FatimaAlrafaei_202406461
// Task: J6 · Member waiting, leave & completed
//
// Summary once every round has been paid out.

import SwiftUI

struct CompletedJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @State private var showCreate = false

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                JamiyaTitle(title: jamiya.name, badge: "Completed", badgeTone: .success)

                VStack(spacing: Space.s8) {
                    BenahIconView(.trophy, size: 28)
                        .foregroundStyle(Color.benah.jamiya)
                        .frame(width: 56, height: 56)
                        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("All \(jamiya.memberCount) rounds completed")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("\(jamiya.shortMonth(ofRound: 1)) – \(jamiya.shortMonth(ofRound: jamiya.memberCount)) · every member received their payout")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(Space.s20)
                .frame(maxWidth: .infinity)
                .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .accessibilityElement(children: .combine)

                VStack(spacing: Space.s12) {
                    InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
                    InfoRow(label: "Payout per round", value: jamiya.payout.formatted())
                    InfoRow(label: "Total paid out", value: (jamiya.payout * jamiya.memberCount).formatted())
                    if let myId, let turn = jamiya.turns[myId] {
                        InfoRow(label: "Your payout", value: jamiya.roundText(turn), valueColor: Color.benah.jamiya)
                    }
                }
                .benahCard()

                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("Payout history").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    ForEach(jamiya.allRounds, id: \.self) { round in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(jamiya.recipient(ofRound: round).map { names.display($0, me: myId) } ?? "–")
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Text(jamiya.roundText(round))
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                            Spacer()
                            StatusBadge("Paid out", tone: .success)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .benahCard()

                Button("Start a new Jam'iya") { showCreate = true }
                    .buttonStyle(.benah(.secondary))
                    .disabled(session.currentUser?.isLimited == true)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .fullScreenCover(isPresented: $showCreate) {
            CreateJamiyaFlow()
        }
    }
}
