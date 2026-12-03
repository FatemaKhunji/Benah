// StartJamiyaView.swift
// Figma: JReady-ReviewStartHostOnly, ScheduleStartDate, StartConfirmation, StartScheduled
//        (all _FatimaAlrafaei_202406461)
// Task: J4 · Choose turns & start
//
// Host only. Review the confirmed order → pick the start date and time on a
// calendar → "Start scheduled". The first contribution and payout are on the
// start date, then on the same day every month.

import SwiftUI

struct StartJamiyaView: View {
    let jamiya: Jamiya

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    private var names: MemberNames { MemberNames.shared }
    private var myId: String? { session.currentUser?.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Start \(jamiya.name)")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Membership").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    checkRow("\(jamiya.joinedIds.count) of \(jamiya.memberCount) members joined")
                    checkRow("Every turn is taken")
                }
                .benahCard()

                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("Amounts").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
                    InfoRow(label: "Payout per turn", value: jamiya.payout.formatted())
                    InfoRow(label: "Runs for", value: "\(jamiya.memberCount) months")
                }
                .benahCard()

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Confirmed order").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    ForEach(jamiya.allRounds, id: \.self) { round in
                        let owner = jamiya.recipient(ofRound: round)
                        let isMine = owner != nil && owner == myId
                        HStack(spacing: Space.s12) {
                            RoundNumber(round: round, highlighted: isMine)
                            Text(owner.map { names.display($0, me: myId) } ?? "Free turn")
                                .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, Space.s8)
                        .background(isMine ? Color.benah.jamiyaTint : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                }
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Ready to start")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                NavigationLink("Choose start date") {
                    ScheduleStartView(jamiya: jamiya) { dismiss() }
                }
                .buttonStyle(.benah(.primary))
            }
        }
    }

    private func checkRow(_ text: String) -> some View {
        HStack(spacing: Space.s8) {
            BenahIconView(.check, size: 14)
                .foregroundStyle(Color.benah.success)
                .frame(width: 22, height: 22)
                .background(Color.benah.successTint, in: Circle())
            Text(text).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Schedule start (calendar + time)

struct ScheduleStartView: View {
    let jamiya: Jamiya
    /// Closes the review screen too once the start is scheduled.
    var onDone: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var day: Date = .now
    @State private var time: Date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var isSaving = false

    /// The chosen day with the chosen time.
    private var startDate: Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private var scheduled: Jamiya {
        var copy = jamiya
        copy.startDate = startDate
        return copy
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("When should it start?")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Pick the start date and time. The first contribution and payout are on the start date, then on the same day every month.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)

                DatePicker("Start date", selection: $day, in: Calendar.current.startOfDay(for: .now)...,
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Color.benah.jamiyaSolid)
                    .benahCard(padding: Space.s12)

                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Start time").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    DatePicker("Start time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
                .benahCard()

                VStack(spacing: Space.s12) {
                    InfoRow(label: "First payout", value: scheduled.date(ofRound: 1).benahDay)
                    InfoRow(label: "Last payout", value: scheduled.lastPayoutDate.benahDay)
                    InfoRow(label: "Payment day", value: "Day \(Calendar.current.component(.day, from: startDate)) of each month")
                }
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Schedule start")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    Task { await schedule() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Schedule start") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
            }
        }
    }

    private func schedule() async {
        guard startDate > .now else {
            toasts.show("Pick a time later than now", tone: .danger, reduceMotion: reduceMotion)
            return
        }
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await JamiyaService(store: session.store, me: me).start(jamiya.id, firstPayout: startDate)
            // The screen switches to the active Jam'iya by itself, so a toast is used
            // here rather than a pop-up that could disappear with this screen.
            toasts.show("Start scheduled: \(jamiya.name) starts on \(startDate.formatted(date: .abbreviated, time: .shortened)). Every member has been notified.",
                        tone: .success, reduceMotion: reduceMotion)
            onDone()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

extension Jamiya {
    var lastPayoutDate: Date { date(ofRound: memberCount) }
}
