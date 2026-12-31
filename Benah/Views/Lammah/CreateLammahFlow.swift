// CreateLammahFlow.swift
// Figma: Create-BasicsPlanningApproach, Create-PickDates, LInviteMembers, InviteMembers-HudaAdded,
//        AvailabilityCalendar, TimeRangeForADay, ReviewAvailability,
//        Create-PlaceFirst, PlaceFirst-ChooseThePlace, Venue-AddAPlace (the "costs money" fields),
//        PlaceFirst-VenueSlots, PlaceFirst-Invite (all _GhufranShehab_202406259)
// Task: L2 · Create Lammah
//
// Same shape as CreateJamiyaFlow: one full-screen flow, one step at a time, a button pinned
// to the bottom, and nothing is saved until the last step.
//
// People first: basics → pick the days it could happen → invite → your own free times
//               → Create Lammah (members then mark their days).
// Place first:  basics → choose the place (name, map link, does it cost money?)
//               → a few days to vote on → invite → Create Lammah (members vote straight away).

import SwiftUI

struct CreateLammahFlow: View {
    /// Called with the new Lammah's id so the list can open it.
    var onCreated: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Hashable { case basics, pickDates, place, placeTimes, invite, myTimes }

    @State private var step: Step = .basics
    @State private var showErrors = false
    @State private var isSaving = false
    @State private var showAgreement = false

    // Basics
    @State private var name = ""
    @State private var details = ""
    @State private var approach: Lammah.PlanningApproach = .dateFirst

    // People first
    /// The days that could work, each with the parts of the day (all day unless the pencil changed it).
    @State private var pickedTimes: [Date: [DayPart]] = [:]
    private var pickedDays: Set<Date> { Set(pickedTimes.keys) }
    @State private var myTimes: [Date: [DayPart]] = [:]
    /// I ticked "None of these days work for me" on the last step.
    @State private var noneWork = false
    /// I ticked "Not sure yet" on the last step.
    @State private var notSure = false
    /// The days my own times can be picked from: the days I offered, or the place's free days.
    private var offeredTimes: [Date: [DayPart]] { approach == .dateFirst ? pickedTimes : placeTimes }

    // Place first
    @State private var placeName = ""
    @State private var mapLink = ""
    @State private var area = ""
    @State private var notes = ""
    @State private var costsMoney = false
    @State private var priceText = ""
    @State private var depositText = ""
    @State private var insuranceText = ""
    @State private var split: VenueCost.Split = .equal
    @State private var childAgeLimit = VenueCost.defaultChildAgeLimit
    @State private var placeTimes: [Date: [DayPart]] = [:]

    // Invite
    @State private var invitees: Set<String> = []
    @State private var groupPicks = GroupPicks()

    // Calendar
    @State private var month: Date = BenahTime.tomorrow // today can't be picked
    @State private var editingDay: EditingDay?

    /// The day whose times are being changed in the sheet.
    struct EditingDay: Identifiable {
        let day: Date
        var id: Date { day }
    }

    private var steps: [Step] {
        approach == .dateFirst
            ? [.basics, .pickDates, .invite, .myTimes]
            : [.basics, .place, .placeTimes, .invite]
    }

    private var isLastStep: Bool { step == steps.last }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    switch step {
                    case .basics: basics
                    case .pickDates: pickDatesStep
                    case .place: placeStep
                    case .placeTimes: placeTimesStep
                    case .invite: inviteStep
                    case .myTimes: myTimesStep
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle(step == .myTimes ? "Your availability" : "New Lammah")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == .basics {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    } else {
                        Button { go(by: -1) } label: { BenahIconView(.back, size: 18) }
                            .accessibilityLabel("Back")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    if step == .myTimes {
                        LammahAnswerStatus(selected: noneWork || notSure ? 0 : myTimes.count,
                                           total: offeredTimes.count, noneWork: noneWork, notSure: notSure)
                    }
                    Button {
                        Task { await next() }
                    } label: {
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text(nextTitle) }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(isSaving)
                }
            }
            .sheet(item: $editingDay) { editing in
                timesSheet(for: editing.day)
            }
            .sheet(isPresented: $showAgreement) {
                GroupTermsSheet(module: .lammah, purpose: .create) { Task { await save() } }
            }
            // The invite step lists phone contacts: ask once, as the Jam'iya flow does.
            .task { await PhoneContacts.requestAccessIfNeeded() }
        }
        .toastHost()
    }

    private var nextTitle: String {
        switch step {
        case .basics: approach == .dateFirst ? "Choose dates" : "Choose the place"
        case .pickDates, .placeTimes: "Invite people"
        case .place: "Add days"
        case .invite: approach == .dateFirst ? "Your availability" : "Create Lammah"
        case .myTimes: "Create Lammah"
        }
    }

    // MARK: - Step · Basics

    private var nameError: String? {
        showErrors && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Give your Lammah a name" : nil
    }

    private var basics: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            title("What are you planning?")
            BenahTextArea(label: "Lammah name", text: $name,
                          isRequired: true, error: nameError, maxLength: LammahRules.nameLimit,
                          singleLine: true)
            BenahTextArea(label: "Description (optional)", text: $details,
                          maxLength: LammahRules.descriptionLimit, showsCounter: false)
            Text("How would you like to plan?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .padding(.top, Space.s4)
            approachCard(.dateFirst, icon: .users, title: "People first",
                         text: "Find a date that suits everyone, then choose the place.")
            approachCard(.placeFirst, icon: .pin, title: "Place first",
                         text: "Choose the place, then find a date that suits everyone.")
        }
    }

    private func approachCard(_ value: Lammah.PlanningApproach, icon: BenahIcon, title: String, text: String) -> some View {
        let isSelected = approach == value
        return Button { approach = value } label: {
            HStack(spacing: Space.s12) {
                BenahIconView(icon, size: 20)
                    .foregroundStyle(Color.benah.lammah)
                    .frame(width: 44, height: 44)
                    .background(isSelected ? Color.benah.bgSurface : Color.benah.lammahTint,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(text).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                RadioView(isSelected: isSelected)
            }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.benah.lammahTint : Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                    .strokeBorder(isSelected ? Color.benah.lammahSolid : Color.benah.borderDefault,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Step · Pick dates (people first)

    /// The host offers days from tomorrow on: today can't be picked.
    private func isFuture(_ day: Date) -> Bool { day > BenahTime.today }

    private var pickDatesStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            title("When could it happen?")
            LammahCalendar(month: $month, showsWeekBoxes: true,
                           isEnabled: isFuture,
                           isSelected: { pickedTimes[$0] != nil },
                           onTap: { day in
                               if pickedTimes[day] != nil { pickedTimes[day] = nil } else { pickedTimes[day] = DayPart.allCases }
                           },
                           onToggleWeek: { days, on in
                               for day in days {
                                   if on { pickedTimes[day] = pickedTimes[day] ?? DayPart.allCases } else { pickedTimes[day] = nil }
                               }
                           },
                           highlightsEnabled: false)
            if !pickedDays.isEmpty {
                // Just the count, small, at the right under the calendar.
                Text("\(pickedDays.count) \(pickedDays.count == 1 ? "day" : "days") selected")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                DayTimesList(items: sorted(pickedTimes)) { editingDay = EditingDay(day: $0.day) }
            }
        }
    }

    /// "Sun 6 – Sat 12 · Sun 13 · Wed 16": days that follow on are joined into one range.
    static func daysText(_ days: Set<Date>) -> String {
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).day().inBahrain
        var runs: [[Date]] = []
        for day in days.sorted() {
            if let last = runs.last?.last, BenahTime.days(from: last, to: day) == 1 {
                runs[runs.count - 1].append(day)
            } else {
                runs.append([day])
            }
        }
        return runs.map { run in
            run.count == 1 ? run[0].formatted(format)
                : "\(run[0].formatted(format)) – \(run[run.count - 1].formatted(format))"
        }.joined(separator: " · ")
    }

    // MARK: - Step · Your free times (people first)

    private var myTimesStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            title("When are you free?", "Tap the days you can make.")
            LammahProposedHeader(allSelected: allMyDaysSelected) {
                noneWork = false
                notSure = false
                for day in offeredTimes.keys { myTimes[day] = myTimes[day] ?? offeredParts(on: day) }
            } onClearAll: {
                myTimes = [:]
            }
            .disabled(isSaving)
            LammahCalendar(style: .compact,
                           month: $month,
                           isEnabled: { offeredTimes[$0] != nil },
                           isSelected: { !noneWork && !notSure && myTimes[$0] != nil },
                           onTap: { day in
                               // Tapping a day unticks the boxes and starts from that day.
                               if noneWork || notSure { noneWork = false; notSure = false; myTimes = [:] }
                               if myTimes[day] != nil { myTimes[day] = nil } else { myTimes[day] = offeredParts(on: day) }
                           },
                           selectedLegend: "Your availability",
                           availableLegend: approach == .dateFirst ? "Proposed days" : "Place is free")
            if !noneWork && !notSure && !myTimes.isEmpty {
                LammahYourTimesHeader()
                DayTimesList(items: sorted(myTimes), canEdit: { canChooseTimes(on: $0.day) }) {
                    editingDay = EditingDay(day: $0.day)
                }
            }
            LammahAnswerOptions(noneWork: $noneWork, notSure: $notSure)
                .disabled(isSaving)
        }
    }

    private var allMyDaysSelected: Bool {
        !noneWork && !notSure && !offeredTimes.isEmpty && offeredTimes.keys.allSatisfy { myTimes[$0] != nil }
    }

    /// The parts of `day` I may pick for myself: only what was offered when the days were picked.
    private func offeredParts(on day: Date) -> [DayPart] {
        (offeredTimes[day] ?? DayPart.allCases).sorted()
    }

    /// A day offered at a single time has nothing to choose.
    private func canChooseTimes(on day: Date) -> Bool { offeredParts(on: day).count > 1 }

    // MARK: - Step · Choose the place (place first)

    private var placeNameError: String? {
        showErrors && placeName.trimmingCharacters(in: .whitespaces).isEmpty ? "Give the place a name" : nil
    }

    private var price: Money? { Money.parse(priceText) }
    private var deposit: Money? { Money.parse(depositText) }
    private var insurance: Money? { Money.parse(insuranceText) }

    private var priceError: String? {
        guard showErrors, costsMoney else { return nil }
        return price == nil ? "Enter the venue price, e.g. 180.000" : nil
    }

    private var depositError: String? {
        guard showErrors, costsMoney, !depositText.isEmpty else { return nil }
        guard let deposit else { return "Enter an amount, e.g. 60.000" }
        if let price, deposit > price { return "The deposit can't be more than the venue price" }
        return nil
    }

    private var insuranceError: String? {
        guard showErrors, costsMoney, !insuranceText.isEmpty, insurance == nil else { return nil }
        return "Enter an amount, e.g. 80.000"
    }

    private var placeStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            title("Choose the place")
            BenahTextArea(label: "Place name", text: $placeName,
                          isRequired: true, error: placeNameError, maxLength: LammahRules.placeNameLimit,
                          showsCounter: false, singleLine: true)
            BenahTextField(label: "Map link (optional)", text: $mapLink,
                           keyboard: .URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            BenahTextArea(label: "Area (optional)", text: $area, maxLength: LammahRules.areaLimit,
                          showsCounter: false, singleLine: true)
            BenahTextArea(label: "Notes (optional)", text: $notes,
                          maxLength: LammahRules.descriptionLimit, showsCounter: false)

            Toggle(isOn: $costsMoney.animation()) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This place costs money").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Turn on to add the price and how it's shared")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .toggleStyle(.benah)
            .padding(Space.s16)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))

            if costsMoney { costFields }
        }
    }

    private var costFields: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            moneyField("Venue price", text: $priceText, isRequired: true, error: priceError)
            moneyField("Booking deposit (optional)", text: $depositText, error: depositError,
                       helper: "Part of the venue price, collected early to book. Usually not refunded.")
            moneyField("Insurance (optional)", text: $insuranceText, error: insuranceError,
                       helper: "Held for damage and returned after the Lammah.")

            LammahSplitPicker(split: $split, childAgeLimit: $childAgeLimit)
        }
    }

    private func moneyField(_ label: String, text: Binding<String>, isRequired: Bool = false,
                            error: String?, helper: String? = nil) -> some View {
        BenahTextField(label: label, text: text, prefix: "BHD", helper: helper,
                       isRequired: isRequired, error: error, keyboard: .decimalPad)
            .onChange(of: text.wrappedValue) { _, newValue in
                let cleaned = CreateJamiyaFlow.cleanAmount(newValue)
                if cleaned != newValue { text.wrappedValue = cleaned }
            }
    }

    // MARK: - Step · When the place is free (place first)

    private var placeTimesStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            title("Which days?",
                  "Pick 2 to 10 days the place is free and that suit you. Your group adds which they're free. Adding a time is optional.")
            LammahCalendar(month: $month, showsWeekBoxes: true,
                           isEnabled: isFuture,
                           isSelected: { placeTimes[$0] != nil },
                           onTap: { day in
                               if placeTimes[day] != nil { placeTimes[day] = nil } else { placeTimes[day] = DayPart.allCases }
                           },
                           onToggleWeek: { days, on in
                               for day in days {
                                   if on { placeTimes[day] = placeTimes[day] ?? DayPart.allCases } else { placeTimes[day] = nil }
                               }
                           },
                           highlightsEnabled: false)
            if !placeTimes.isEmpty {
                // As on the people-first calendar.
                Text("\(placeTimes.count) \(placeTimes.count == 1 ? "day" : "days") selected")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                DayTimesList(items: sorted(placeTimes)) { editingDay = EditingDay(day: $0.day) }
            }
        }
    }

    // MARK: - Step · Invite

    private var inviteStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Who is invited?")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s8)
                Text("\(invitees.count) invited")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(invitees.isEmpty ? Color.benah.textSecondary : Color.benah.lammah)
                    .accessibilityLabel("\(invitees.count) of up to \(LammahRules.maxInvites) people invited")
            }
            Text("Pick at least \(LammahRules.minInvites) people. A Lammah is for \(LammahRules.minPeople) to \(LammahRules.maxPeople) people, including you.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            PeoplePicker(selected: $invitees, module: .lammah, placesLeft: LammahRules.maxInvites, showsMe: true, fullNames: true,
                         groupPicks: $groupPicks)
        }
    }

    // MARK: - Times sheet

    @ViewBuilder
    private func timesSheet(for day: Date) -> some View {
        // Which list the pencil belongs to depends on the step it was tapped on.
        let list: TimesList = step == .pickDates ? .picked : (step == .placeTimes ? .place : .mine)
        DayTimesSheet(day: day,
                      initial: times(in: list)[day] ?? [],
                      allowed: list == .mine ? offeredParts(on: day) : DayPart.allCases,
                      onSave: { parts in setTimes(parts, for: day, in: list) })
    }

    private enum TimesList { case picked, mine, place }

    private func times(in list: TimesList) -> [Date: [DayPart]] {
        switch list {
        case .picked: pickedTimes
        case .mine: myTimes
        case .place: placeTimes
        }
    }

    private func setTimes(_ parts: [DayPart]?, for day: Date, in list: TimesList) {
        switch list {
        case .picked: pickedTimes[day] = parts
        case .mine: myTimes[day] = parts
        case .place: placeTimes[day] = parts
        }
    }

    private func sorted(_ times: [Date: [DayPart]]) -> [DayTimes] {
        times.map { DayTimes(day: $0.key, parts: $0.value) }.sorted { $0.day < $1.day }
    }

    // MARK: - Shared bits

    private func title(_ text: String, _ subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(text)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }

    // MARK: - Navigation

    private func go(by offset: Int) {
        guard let index = steps.firstIndex(of: step) else { return }
        let target = index + offset
        guard steps.indices.contains(target) else { return }
        showErrors = false
        if steps[target] == .myTimes { keepOnlyOfferedTimes() }
        withAnimation { step = steps[target] }
        // Open the calendar on the first offered day's month.
        if step == .myTimes, let first = offeredTimes.keys.min() { month = first }
    }

    /// Days removed, or parts of a day taken away, can't stay in my own times.
    private func keepOnlyOfferedTimes() {
        for (day, mine) in myTimes {
            let kept = mine.filter { offeredTimes[day]?.contains($0) ?? false }
            myTimes[day] = kept.isEmpty ? nil : kept
        }
    }

    private func fail(_ message: String) -> Bool {
        toasts.show(message, tone: .danger, reduceMotion: reduceMotion)
        return false
    }

    /// Checks the current step. Shows the errors if something's missing.
    private func validate(_ current: Step) -> Bool {
        switch current {
        case .basics:
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { showErrors = true; return false }
        case .pickDates:
            guard !pickedDays.isEmpty else { return fail("Pick at least one day that could work") }
        case .place:
            guard !placeName.trimmingCharacters(in: .whitespaces).isEmpty else { showErrors = true; return false }
            if costsMoney {
                showErrors = true // the amount errors below only show with showErrors on
                guard priceError == nil, depositError == nil, insuranceError == nil else {
                    return fail("Fix the highlighted amounts to continue")
                }
            }
        case .placeTimes:
            guard (2...10).contains(placeTimes.count) else { return fail("Pick 2 to 10 days") }
        case .invite:
            guard invitees.count >= LammahRules.minInvites else {
                return fail("Invite at least \(LammahRules.minInvites) people")
            }
            guard invitees.count <= LammahRules.maxInvites else {
                return fail("You can invite up to \(LammahRules.maxInvites) people")
            }
        case .myTimes:
            guard noneWork || notSure || !myTimes.isEmpty else { return fail("Mark at least one day you're free") }
        }
        showErrors = false
        return true
    }

    private func next() async {
        guard validate(step) else { return }
        if isLastStep {
            // The rules are accepted once per account.
            if session.hasAcceptedTerms(for: .lammah) { await save() } else { showAgreement = true }
        } else {
            go(by: 1)
        }
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        // Every earlier step must still be right (e.g. after going back and clearing a field).
        for earlier in steps {
            guard validate(earlier) else {
                withAnimation { step = earlier }
                return
            }
        }
        isSaving = true
        defer { isSaving = false }

        var new = LammahService.NewLammah(
            title: name.trimmingCharacters(in: .whitespaces),
            description: details.trimmingCharacters(in: .whitespacesAndNewlines),
            approach: approach,
            invitees: Array(invitees))
        new.myAvailability = noneWork || notSure ? [] : sorted(myTimes)
        new.skipsVote = notSure
        switch approach {
        case .dateFirst:
            new.candidateDates = Array(pickedDays)
            new.candidateTimes = sorted(pickedTimes)
        case .placeFirst:
            new.placeTimes = sorted(placeTimes)
            var cost: VenueCost?
            if costsMoney, let price {
                cost = VenueCost(price: price, deposit: deposit,
                                 insurance: insurance, split: split,
                                 childAgeLimit: split == .weighted ? childAgeLimit : nil)
            }
            new.venue = Venue(id: session.store.newId(),
                              name: placeName.trimmingCharacters(in: .whitespaces),
                              mapLink: mapLink.trimmingCharacters(in: .whitespaces),
                              area: area.trimmingCharacters(in: .whitespaces),
                              notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                              suggestedBy: me.id, cost: cost)
        }

        do {
            let lammah = try await LammahService(store: session.store, me: me).create(new)
            toasts.show("\(lammah.title) created and \(invitees.count) invitation\(invitees.count == 1 ? "" : "s") sent.",
                        tone: .success, reduceMotion: reduceMotion)
            onCreated(lammah.id)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            dismiss()
        } catch let error as LammahError {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        } catch {
            toasts.show("Your Lammah couldn't be created. Check your connection and try again.",
                        tone: .danger, reduceMotion: reduceMotion)
            print("⚠️ Create Lammah: \(error)")
        }
    }
}
