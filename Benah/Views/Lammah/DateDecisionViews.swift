// DateDecisionViews.swift
// Finding the date (Figma rows 1–3 and 5):
//   Matching-SeveralOptions / OneOptionForEveryone / NoFullOverlap,
//   AskTheGroupToProceed, GroupVote-GoAhead…, PickNewDates-NewVote,
//   VoteOnADate, VoteResults (including a tie) and the place-first vote.

import SwiftUI

extension Lammah {
    /// Fixes the date. Next comes the place (people first) or the final check (place known).
    mutating func confirmDate(_ option: DateOption) {
        confirmedOption = option
        groupQuestion = nil
        stage = confirmedVenueId != nil ? .finalCheck : .choosingVenue
        for id in option.unavailableIds where attendance[id] == nil {
            attendance[id] = Attendance(going: false, children: 0)
        }
    }

    mutating func startDateVote(with options: [DateOption]) {
        dateOptions = options
        dateVotes = [:]
        stage = .dateVote
        voteClosesAt = LammahDay.calendar.date(byAdding: .day, value: 3, to: .now)
    }
}

/// "Fri 11 Dec" + "Maghrib – Isha · 6:00 – 11:00 pm · 5 hours"
private func optionTexts(_ option: DateOption, in lammah: Lammah) -> (title: String, subtitle: String) {
    let title = LammahDay.short(option.day)
    if lammah.approach == .placeFirst {
        let total = max(lammah.joinedIds.count, 1)
        return (title, "\(LammahTime.shortName(option.slot)) · \(option.availableIds.count) of \(total) can come")
    }
    return (title, LammahTime.describe(option.slot, withLength: true))
}

// MARK: - Matching

struct MatchingView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var choosingMyself = false
    @State private var chosen: DateOption?
    @State private var asking: DateOption?

    private var full: [DateOption] { lammah.fullMatches(in: lammah.dateOptions) }
    private var replied: Int { lammah.respondedIds.count }
    private var members: Int { lammah.joinedIds.count }

    var body: some View {
        LammahScreen(title: lammah.title, trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            if full.count >= 2 {
                several
            } else if let only = full.first {
                one(only)
            } else {
                none
            }
        } bottom: {
            if full.count >= 2 {
                if choosingMyself {
                    Button(chosen.map { "Confirm \(LammahDay.short($0.day))" } ?? "Pick one") {
                        if let chosen { confirm(chosen) }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(chosen == nil)
                    Button("Let the group vote instead") { choosingMyself = false }
                        .buttonStyle(.benah(.tertiary))
                } else {
                    Button("Start a vote") { startVote() }
                        .buttonStyle(.benah(.primary))
                    Button("Choose one myself") { choosingMyself = true }
                        .buttonStyle(.benah(.tertiary))
                }
            } else if let only = full.first {
                Button("Confirm \(LammahDay.short(only.day))") { confirm(only) }
                    .buttonStyle(.benah(.primary))
            } else if let best = lammah.dateOptions.first {
                Button("Extend the date range") { navigator.push(.pickNewDates(lammah.id)) }
                    .buttonStyle(.benah(.primary))
                Button("Ask the group about \(LammahDay.short(best.day))") { asking = best }
                    .buttonStyle(.benah(.secondary))
            } else {
                Button("Extend the date range") { navigator.push(.pickNewDates(lammah.id)) }
                    .buttonStyle(.benah(.primary))
            }
        }
        .sheet(item: $asking) { option in
            AskGroupSheet(lammah: lammah, option: option)
        }
    }

    private var several: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            StatusBadge("All \(replied) shared availability", tone: .success)
            LammahHeading(title: "\(full.count) times work for everyone",
                          subtitle: choosingMyself
                            ? "Pick the one you want to go with."
                            : "These windows overlap for all \(replied) members. Let the group vote to choose one.")
            ForEach(full) { option in
                let texts = optionTexts(option, in: lammah)
                let isChosen = choosingMyself && chosen == option
                OptionCard(day: option.day, title: texts.title, subtitle: texts.subtitle, isSelected: isChosen) {
                    if choosingMyself { RadioView(isSelected: isChosen) }
                } footer: {
                    AvailableLabel(text: "\(option.availableIds.count) of \(replied) available")
                }
                .onTapGesture { if choosingMyself { chosen = option } }
            }
        }
    }

    private func one(_ option: DateOption) -> some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            StatusBadge("Updated · all \(replied) responded", tone: .success)
            LammahHeading(title: "One time works for everyone")
            let texts = optionTexts(option, in: lammah)
            OptionCard(day: option.day, title: texts.title, subtitle: texts.subtitle, isSelected: true) {
                EmptyView()
            } footer: {
                AvailableLabel(text: "\(option.availableIds.count) of \(replied) available")
            }
            Text("No vote is needed. Confirm it so everyone can plan around it.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var none: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            StatusBadge("\(replied) of \(members) shared availability", tone: .neutral)
            LammahHeading(title: "No time works for everyone",
                          subtitle: "Here are the closest matches. Nobody is removed from the plan unless the group agrees.")
            ForEach(Array(lammah.dateOptions.prefix(3).enumerated()), id: \.element.id) { index, option in
                closeMatch(option, isBest: index == 0)
            }
            if lammah.dateOptions.isEmpty {
                InfoBanner(text: "Nobody shared a time on the same day yet. Try other days.", tone: .warning)
            }
        }
    }

    private func closeMatch(_ option: DateOption, isBest: Bool) -> some View {
        let total = option.availableIds.count + option.unavailableIds.count
        let base = LammahTime.describe(option.slot)
        let subtitle = isBest ? "\(base) · best match" : "\(base) · \(feed.firstNames(option.unavailableIds)) unavailable"
        return OptionCard(day: option.day, title: LammahDay.short(option.day), subtitle: subtitle,
                          isSelected: isBest, highlightBadge: isBest) {
            StatusBadge("\(option.availableIds.count) of \(total)", tone: .warning)
        } footer: {
            if isBest && !option.unavailableIds.isEmpty {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Divider()
                    Text("Not available at this time").benahFont(.captionStrong).foregroundStyle(Color.benah.danger)
                    ForEach(option.unavailableIds, id: \.self) { id in
                        PersonRow(initials: feed.initials(id), name: feed.name(id)) {
                            StatusBadge("Unavailable", tone: .danger)
                        }
                    }
                }
            }
        }
    }

    private func startVote() {
        var copy = lammah
        copy.startDateVote(with: full)
        Task { await feed.save(copy) }
        toasts.show("Date vote started")
    }

    private func confirm(_ option: DateOption) {
        var copy = lammah
        copy.confirmDate(option)
        Task { await feed.save(copy) }
    }
}

// MARK: - Ask the group

struct AskGroupSheet: View {
    let lammah: Lammah
    let option: DateOption

    @Environment(LammahFeed.self) private var feed
    @Environment(\.dismiss) private var dismiss

    private var names: String { feed.firstNames(option.unavailableIds) }
    private var when: String { "\(LammahDay.short(option.day)), \(LammahTime.describe(option.slot).replacingOccurrences(of: " · ", with: ", "))" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                Text("Ask the group?").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    BenahIconView(.close, size: 18)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Text("\(names) \(option.unavailableIds.count == 1 ? "is" : "are") not free on \(LammahDay.short(option.day)). Ask everyone, including them, whether to go ahead without them.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("Question sent to all \(lammah.joinedIds.count) members").benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("“Go ahead on \(when), without \(names)?”").benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(Space.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            Button("Send question") { send() }
                .buttonStyle(.benah(.primary))
            Button("Cancel") { dismiss() }
                .buttonStyle(.benah(.tertiary))
        }
        .padding(Space.s20)
        .presentationDetents([.height(460)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.xl)
    }

    private func send() {
        guard let uid = feed.currentUserId else { return }
        var copy = lammah
        copy.groupQuestion = GroupQuestion(option: option, excludedIds: option.unavailableIds, answers: [uid: true])
        copy.stage = .groupDecision
        Task { await feed.save(copy) }
        dismiss()
    }
}

// MARK: - Group decision

struct GroupDecisionView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var question: GroupQuestion? { lammah.groupQuestion }

    private var asked: [String] {
        lammah.joinedIds.filter { !(question?.excludedIds.contains($0) ?? false) }
    }
    private var agree: Int { asked.filter { question?.answers[$0] == true }.count }
    private var disagree: Int { asked.filter { question?.answers[$0] == false }.count }
    private var waiting: Int { asked.count - agree - disagree }

    /// Asked people first, then the people who can't come.
    private var people: [String] { asked + (question?.excludedIds ?? []) }

    var body: some View {
        LammahScreen(title: "Group decision") {
            if let question {
                LammahHeading(title: "Go ahead without \(feed.firstNames(question.excludedIds))?")

                if asked.contains(uid) {
                    Text("Your answer").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                    VStack(spacing: 0) {
                        RadioRow(title: "Agree, go ahead", isSelected: question.answers[uid] == true) { answer(true) }
                        RadioRow(title: "Disagree, find new dates", isSelected: question.answers[uid] == false) { answer(false) }
                    }
                    .benahCard()
                }

                VStack(spacing: Space.s8) {
                    KeyValueRow(label: "Agree", value: "\(agree)", valueColor: Color.benah.success)
                    KeyValueRow(label: "Waiting", value: "\(waiting)", valueColor: Color.benah.warning)
                    KeyValueRow(label: "Disagree", value: "\(disagree)", valueColor: Color.benah.danger)
                }
                .benahCard()

                CardList(items: people.map { PersonID(id: $0) }) { person in
                    PersonRow(initials: feed.initials(person.id), name: feed.name(person.id)) {
                        badge(for: person.id, question: question)
                    }
                }

                if isHost {
                    InfoBanner(title: waiting == 0 ? "Everyone who can come has answered" : "Waiting for \(waiting) \(waiting == 1 ? "answer" : "answers")",
                               text: "\(agree) agree, \(disagree == 0 ? "nobody disagrees" : "\(disagree) disagree"). You decide: create the Lammah on \(LammahDay.short(question.option.day)), or pick new dates.",
                               tone: .warning)
                } else {
                    InfoBanner(text: "\(feed.firstName(lammah.hostId)) decides once everyone has answered.", tone: .info)
                }
            }
        } bottom: {
            if isHost, let question {
                Button("Create Lammah on \(LammahDay.short(question.option.day))") { goAhead(question) }
                    .buttonStyle(.benah(.primary))
                Button("Pick new dates") { navigator.push(.pickNewDates(lammah.id)) }
                    .buttonStyle(.benah(.secondary))
            }
        }
    }

    @ViewBuilder
    private func badge(for id: String, question: GroupQuestion) -> some View {
        if question.excludedIds.contains(id) {
            StatusBadge("Informed · unavailable", tone: .neutral)
        } else if let answer = question.answers[id] {
            StatusBadge(answer ? "Agree" : "Disagree", tone: answer ? .success : .danger)
        } else {
            StatusBadge("Waiting", tone: .warning)
        }
    }

    private func answer(_ agrees: Bool) {
        var copy = lammah
        copy.groupQuestion?.answers[uid] = agrees
        Task { await feed.save(copy) }
    }

    private func goAhead(_ question: GroupQuestion) {
        var copy = lammah
        copy.confirmDate(question.option)
        Task { await feed.save(copy) }
    }
}

// MARK: - Pick new dates

struct PickNewDatesView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var newDays: Set<DayKey> = []

    /// The best option of the last round, carried into the new one.
    private var best: DateOption? { lammah.groupQuestion?.option ?? lammah.dateOptions.first }

    private var months: [Date] {
        let start = LammahDay.startOfMonth(.now)
        return (0..<6).map { LammahDay.addMonths($0, to: start) }
    }

    private func pickable(_ day: DayKey) -> Bool { day > LammahDay.today && day != best?.day }

    var body: some View {
        LammahScreen(title: lammah.title) {
            LammahHeading(title: "Pick new dates",
                          subtitle: "Tap the new days to add. Everyone adds their free times again, and the new vote also includes the top pick from the last vote.")
            LammahCalendar(months: months, showsWeekColumn: true, legend: LammahCalendar.LegendItem.pickLegend,
                           style: { day in
                               guard pickable(day) else { return .plain }
                               return newDays.contains(day) ? .selected(caption: nil) : .available
                           },
                           onTap: { day in
                               guard pickable(day) else { return }
                               if newDays.contains(day) { newDays.remove(day) } else { newDays.insert(day) }
                           },
                           onWeek: { days in
                               if days.allSatisfy({ newDays.contains($0) }) { newDays.subtract(days) } else { newDays.formUnion(days) }
                           })
            SelectedDaysSummary(count: newDays.count, keys: Array(newDays),
                                label: newDays.count == 1 ? "1 new day" : "\(newDays.count) new days")
            if let best {
                let total = best.availableIds.count + best.unavailableIds.count
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also in the new vote · most picked last time")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    Text("\(LammahDay.short(best.day)) · \(LammahTime.shortName(best.slot)) · \(best.availableIds.count) of \(total)")
                        .benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                }
                .padding(Space.s16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Color.benah.borderDefault) }
            }
        } bottom: {
            Button("Start new vote") { start() }
                .buttonStyle(.benah(.primary))
                .disabled(newDays.isEmpty)
        }
    }

    private func start() {
        var copy = lammah
        var days = newDays.sorted().map { DaySlot(day: $0) }
        if let best { days.append(best.slot) }
        copy.candidateDays = days.sorted { $0.day < $1.day }
        copy.previousBest = best
        // Everyone (the organiser too) adds their times again, for all the days.
        copy.availability = [:]
        copy.dateOptions = []
        copy.dateVotes = [:]
        copy.groupQuestion = nil
        copy.stage = .collectingAvailability
        Task { await feed.save(copy) }
        toasts.show("New dates sent to everyone")
        navigator.pop()
    }
}

// MARK: - Vote on a date

struct VoteOnDateView: View {
    let lammah: Lammah
    let isPushed: Bool

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @State private var choice: String?

    private var uid: String { feed.currentUserId ?? "" }

    private var subtitle: String {
        var text = lammah.approach == .placeFirst
            ? "These are the times the place is free."
            : (lammah.dateOptions.allSatisfy { $0.unavailableIds.isEmpty }
                ? "Everyone is available for all \(lammah.dateOptions.count == 3 ? "three" : "of them")."
                : "Pick the time that suits you best.")
        if let closes = lammah.voteClosesAt { text += " Voting closes \(LammahDay.dateAndTime(closes))." }
        return text
    }

    var body: some View {
        LammahScreen(title: lammah.approach == .placeFirst ? lammah.title : "Vote on a date",
                     trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            LammahHeading(title: lammah.approach == .placeFirst ? "Which time suits you best?" : "Which time suits you best for \(lammah.title)?",
                          subtitle: subtitle)
            ForEach(lammah.dateOptions) { option in
                let texts = optionTexts(option, in: lammah)
                let selected = choice == option.id
                Button { choice = option.id } label: {
                    OptionCard(day: option.day, title: texts.title, subtitle: texts.subtitle, isSelected: selected) {
                        RadioView(isSelected: selected)
                    }
                }
                .buttonStyle(.plain)
            }
        } bottom: {
            Button("Submit my vote") { submit() }
                .buttonStyle(.benah(.primary))
                .disabled(choice == nil)
            if lammah.isHost(uid) && !isPushed {
                Button("See results so far") { navigator.push(.voteResults(lammah.id)) }
                    .buttonStyle(.benah(.tertiary))
            }
        }
        .onAppear { if choice == nil { choice = lammah.dateVotes[uid] ?? lammah.dateOptions.first?.id } }
    }

    private func submit() {
        guard let choice else { return }
        var copy = lammah
        copy.dateVotes[uid] = choice
        Task { await feed.save(copy) }
        toasts.show("Vote sent")
        if isPushed { navigator.pop() }
    }
}

// MARK: - Vote results

struct VoteResultsView: View {
    let lammah: Lammah

    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @State private var tieChoice: String?

    private var uid: String { feed.currentUserId ?? "" }
    private var isHost: Bool { lammah.isHost(uid) }
    private var total: Int { max(lammah.joinedIds.count, 1) }
    private var leaders: [DateOption] { lammah.dateLeaders }
    private var isTie: Bool { leaders.count > 1 }
    private var allVoted: Bool { lammah.dateVotes.count >= lammah.joinedIds.count }

    private var sorted: [DateOption] {
        lammah.dateOptions.sorted { a, b in
            let va = lammah.dateVoteCount(a), vb = lammah.dateVoteCount(b)
            return va != vb ? va > vb : a.day < b.day
        }
    }

    private var heading: String {
        if leaders.isEmpty { return "No votes yet" }
        if isTie { return "It's a tie" }
        return "\(LammahDay.short(leaders[0].day)) is the favourite"
    }

    /// The option the host would confirm now.
    private var toConfirm: DateOption? {
        if isTie { return leaders.first { $0.id == tieChoice } }
        return leaders.first
    }

    var body: some View {
        LammahScreen(title: "Vote results", trailingIcon: .users, trailingLabel: "Participants",
                     trailingAction: { navigator.push(.participants(lammah.id)) }) {
            StatusBadge(allVoted ? "Voting closed · \(lammah.dateVotes.count) of \(total) voted"
                                 : "Voting open · \(lammah.dateVotes.count) of \(total) voted",
                        tone: .neutral)
            LammahHeading(title: heading)
            ForEach(sorted) { option in
                let texts = optionTexts(option, in: lammah)
                let votes = lammah.dateVoteCount(option)
                let leading = leaders.contains(option)
                OptionCard(day: option.day, title: texts.title, subtitle: texts.subtitle,
                           isSelected: leading, highlightBadge: leading) {
                    EmptyView()
                } footer: {
                    HStack(spacing: Space.s12) {
                        VoteBar(fraction: Double(votes) / Double(total))
                        Text(votes == 1 ? "1 vote" : "\(votes) votes")
                            .benahFont(.captionStrong).foregroundStyle(Color.benah.textPrimary)
                    }
                }
            }

            if isTie && isHost {
                let names = leaders.map { LammahDay.short($0.day) }
                InfoBanner(text: "\(names.joined(separator: " and ")) tied with \(lammah.dateVoteCount(leaders[0])) votes each. As the host, you choose which one to go with.",
                           tone: .info)
                Text("Which one do you want to go with?").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                VStack(spacing: 0) {
                    ForEach(leaders) { option in
                        RadioRow(title: "\(LammahDay.short(option.day)) · \(LammahTime.shortName(option.slot))",
                                 isSelected: tieChoice == option.id) { tieChoice = option.id }
                    }
                }
                .benahCard()
            } else if let mine = lammah.dateVotes[uid], let option = lammah.dateOptions.first(where: { $0.id == mine }) {
                InfoBanner(text: "Your vote: \(LammahDay.short(option.day)).", tone: .info)
            }
            if !isHost {
                InfoBanner(text: "\(feed.firstName(lammah.hostId)) confirms the date when voting closes.", tone: .info)
            }
        } bottom: {
            if isHost && lammah.stage == .dateVote {
                Button(toConfirm.map { "Confirm \(LammahDay.short($0.day))" } ?? (isTie ? "Choose one above" : "Waiting for votes")) {
                    if let toConfirm { confirm(toConfirm) }
                }
                .buttonStyle(.benah(.primary))
                .disabled(toConfirm == nil)
            }
            if lammah.stage == .dateVote && lammah.dateVotes[uid] != nil {
                Button("Change my vote") { navigator.push(.vote(lammah.id)) }
                    .buttonStyle(.benah(.tertiary))
            }
        }
        .onAppear { if tieChoice == nil { tieChoice = leaders.first?.id } }
    }

    private func confirm(_ option: DateOption) {
        var copy = lammah
        copy.confirmDate(option)
        Task { await feed.save(copy) }
        // If this screen was pushed on top of the vote, go back to the Lammah.
        if navigator.path.last == LammahRoute.voteResults(lammah.id) { navigator.pop() }
    }
}
