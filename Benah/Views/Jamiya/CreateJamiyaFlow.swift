// CreateJamiyaFlow.swift
// Figma: Create-NameDescription, Calculator-MembersMonthly, Calculator-PayoutMembers,
//        Calculator-ValidationErrors, FixTheHighlightedAmountToContinue, ReviewTerms
//        (all _FatimaAlrafaei_202406461)
// Task: J2 · Create Jam'iya & calculator
//
// Step 1 name · Step 2 amount (one big number + members) · Step 3 invite people (can be skipped) → Create
// (the host agrees to the terms) → the Jam'iya's own page opens. That page shows
// every detail and has Edit, so it acts as the review, and nothing is final until the start.
//
// The same screens (steps 1–2) EDIT a Jam'iya before it starts (pass `editing`).
// One member = one turn = one month, so the number of members is also the
// number of months the Jam'iya runs.

import SwiftUI

struct CreateJamiyaFlow: View {
    /// Pass a Jam'iya to edit it instead of creating a new one.
    var editing: Jamiya? = nil
    /// Editing only: the step to open on (3 = start date, from "Pick a new start date").
    var startStep: Int = 1
    /// Called with the new Jam'iya's id so the list can open it.
    var onCreated: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 1
    @State private var name = ""
    @State private var details = ""
    @State private var memberCount = JamiyaRules.minMembers
    /// Which amount the host types: the monthly contribution or the payout.
    @State private var amountMode: AmountMode = .monthly
    @State private var amountText = "50"
    /// The last payout typed, so switching there and back shows the same number.
    @State private var lastPayoutText: String?
    @FocusState private var amountFocused: Bool
    @State private var showErrors = false
    @State private var isSaving = false
    /// People to invite as soon as the Jam'iya is created (step 3).
    @State private var invitees: Set<String> = []
    @State private var groupPicks = GroupPicks()
    /// First payment and payout day. Default: today in Bahrain, so the calendar opens on
    /// the current month with today picked (it used to add a month and open on next month).
    @State private var startDate: Date = Jamiya.defaultStartDate()
    @State private var didLoad = false
    @State private var showAgreement = false
    @State private var confirmLostTurns = false

    private var isEditing: Bool { editing != nil }
    /// Others are in or invited: only the start date can move.
    private var isDateOnly: Bool { editing.map { !$0.canEditDetails } ?? false }
    /// Creating: name, amounts, invite. Editing: name, amounts.
    private var lastStep: Int { isEditing ? 3 : 4 }
    private var minMembers: Int { editing?.minimumMemberCount ?? JamiyaRules.minMembers }

    // MARK: Calculator

    /// The calculator works both ways: monthly → payout, or payout → monthly.
    enum AmountMode: CaseIterable {
        case monthly, payout
        var title: String { self == .monthly ? "Monthly amount" : "Payout amount" }
        var quickPicks: [Int] { self == .monthly ? [50, 100, 250, 500] : [500, 1000, 2000, 5000] }
    }

    private var typedAmount: Money? { Money.parse(amountText) }

    /// What each member pays a month: typed, or worked out from the payout.
    private var monthly: Money? {
        switch amountMode {
        case .monthly: typedAmount
        case .payout: typedAmount.map { JamiyaRules.monthly(forPayout: $0, members: memberCount) }
        }
    }

    /// The least and most that can be typed. For a payout it follows the number of members.
    private var amountLimits: (least: Money, most: Money) {
        let times = amountMode == .monthly ? 1 : memberCount
        return (JamiyaRules.minMonthly * times, JamiyaRules.maxMonthly * times)
    }

    /// "BHD 10,000": the limits are always whole dinars.
    private func wholeDinars(_ amount: Money) -> String { "BHD \((amount.fils / 1000).formatted())" }

    /// "Per member · BHD 10 to 10,000"
    private var limitsNote: String {
        let who = amountMode == .monthly ? "Per member" : "Each member gets this once"
        let most = (amountLimits.most.fils / 1000).formatted()
        return "\(who) · \(wholeDinars(amountLimits.least)) to \(most)"
    }

    /// Switches what is typed and converts the number, so the Jam'iya itself stays the same.
    private func switchMode(to mode: AmountMode) {
        guard mode != amountMode else { return }
        let currentMonthly = monthly
        if amountMode == .payout { lastPayoutText = amountText }
        if let currentMonthly {
            if mode == .monthly {
                amountText = Self.fieldText(currentMonthly)
            } else if let last = lastPayoutText, let lastPayout = Money.parse(last),
                      JamiyaRules.monthly(forPayout: lastPayout, members: memberCount) == currentMonthly {
                amountText = last
            } else {
                amountText = Self.fieldText(currentMonthly * memberCount)
            }
        }
        amountMode = mode
        showErrors = false
    }

    /// "300", or "333.334" when there are fils.
    private static func fieldText(_ amount: Money) -> String {
        amount.fils % 1000 == 0 ? String(amount.fils / 1000) : amount.jamiyaFieldText
    }

    /// Only for a valid amount, so BHD 1 never shows a payout.
    private var payout: Money? { amountProblem == nil ? monthly.map { ($0 * memberCount).shownPayout(members: memberCount) } : nil }

    private var nameError: String? {
        guard let problem = JamiyaRules.nameProblem(name, original: editing?.name) else { return nil }
        // Too long shows straight away; an empty name only after Next.
        return showErrors || !name.trimmingCharacters(in: .whitespaces).isEmpty ? problem : nil
    }

    private var amountProblem: String? {
        guard let monthly else { return "Enter an amount, e.g. 50.000" }
        if monthly < JamiyaRules.minMonthly { return "Each member must pay at least \(JamiyaRules.minMonthly.formatted()) a month" }
        if monthly > JamiyaRules.maxMonthly { return "Each member can pay at most \(JamiyaRules.maxMonthly.formatted()) a month" }
        return nil
    }

    enum AmountIssue: Equatable {
        case empty, tooLow, tooHigh
    }

    private func message(for issue: AmountIssue) -> String {
        switch issue {
        case .empty: "Enter an amount"
        case .tooLow: "Too low. The least is \(wholeDinars(amountLimits.least))."
        case .tooHigh: "Too high. The most is \(wholeDinars(amountLimits.most))."
        }
    }

    private func fix(for issue: AmountIssue) -> Money? {
        switch issue {
        case .empty: nil
        case .tooLow: amountLimits.least
        case .tooHigh: amountLimits.most
        }
    }

    /// Only after Continue is pressed; typing again clears it until the next Continue.
    private var amountIssue: AmountIssue? {
        guard showErrors else { return nil }
        guard let monthly else { return .empty }
        if monthly > JamiyaRules.maxMonthly { return .tooHigh }
        if monthly < JamiyaRules.minMonthly { return .tooLow }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    if !isEditing {
                        StepProgressHeader(step: step, total: 4)
                    }
                    switch step {
                    case 1: basics
                    case 2: calculator
                    case 3: startDateStep
                    default: invite
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationTitle(isDateOnly ? "New start date" : isEditing ? "Edit Jam'iya" : "New Jam'iya")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 1 || isDateOnly {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    } else {
                        Button { withAnimation { step = max(step - 1, 1) } } label: { BenahIconView(.back, size: 18) }
                            .accessibilityLabel("Back")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    if step == 4 {
                        Text("You can share a join code after creating")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textTertiary)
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
            .onAppear(perform: loadEditing)
            .sheet(isPresented: $showAgreement) {
                GroupTermsSheet(module: .jamiya, purpose: .create) { Task { await save() } }
            }
            .alert(lostTurnsTitle, isPresented: $confirmLostTurns) {
                Button("Save") { Task { await save() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(ListFormatter.localizedString(byJoining: lostTurnNames)) chose a round above \(memberCount). They'll be asked to pick again.")
            }
        }
        .toastHost()
    }

    private var nextTitle: String {
        if step == lastStep { return isEditing ? "Save changes" : "Create Jam'iya" }
        return step == 1 ? "Next" : "Continue"
    }

    // MARK: - Step 1 · Basics

    private var basics: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text(isEditing ? "Name and description" : "Name your Jam'iya")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            BenahTextArea(label: "Jam'iya name", text: $name, placeholder: "e.g. Family Circle",
                          isRequired: true, error: nameError, maxLength: JamiyaRules.nameLimit,
                          typingLimit: max(JamiyaRules.nameLimit, editing?.name.count ?? 0), singleLine: true)
            BenahTextArea(label: "Description (optional)", text: $details,
                          placeholder: "e.g. Family savings",
                          maxLength: JamiyaRules.descriptionLimit)
        }
    }

    // MARK: - Step 2 · Calculator

    /// One question, one big number, a quiet members row and a one-line result.
    private var calculator: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            amountModePicker

            Text(amountMode == .monthly ? "Monthly contribution" : "Payout")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            // Option B3: a boxed amount field that turns red, with a one-tap fix.
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                    Text("BHD")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textSecondary)
                    TextField(amountMode == .monthly ? "50" : "1000", text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                        .benahFont(.amountL)
                        .foregroundStyle(Color.benah.textPrimary)
                        .tint(Color.benah.jamiyaSolid)
                        .accessibilityLabel(amountMode == .monthly
                                            ? "Monthly amount per member in Bahraini dinars"
                                            : "Payout for each member in Bahraini dinars")
                        .onChange(of: amountText) { _, newValue in
                            let cleaned = Self.cleanAmount(newValue)
                            if cleaned != newValue { amountText = cleaned }
                            showErrors = false // red only comes back on the next Continue
                        }
                }
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s12)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(amountIssue != nil ? Color.benah.danger
                                      : amountFocused ? Color.benah.brandNavy : Color.benah.borderDefault,
                                      lineWidth: amountIssue != nil || amountFocused ? 2 : 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { amountFocused = true }

                if let issue = amountIssue {
                    Label(message(for: issue), systemImage: "exclamationmark.circle.fill")
                        .benahFont(.captionStrong)
                        .foregroundStyle(Color.benah.danger)
                    if let limit = fix(for: issue) {
                        Button {
                            amountText = String(limit.fils / 1000)
                            amountFocused = false
                        } label: {
                            Text("Use \(wholeDinars(limit))")
                                .benahFont(.labelM)
                                .foregroundStyle(Color.benah.brandNavy)
                                .padding(.horizontal, Space.s16)
                                .padding(.vertical, Space.s8)
                                .background(Color.benah.brandNavyTint, in: Capsule())
                                .largeTapArea()
                        }
                    }
                } else {
                    Text(limitsNote)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textTertiary)
                }

                // Quick picks
                HStack(spacing: Space.s8) {
                    ForEach(amountMode.quickPicks, id: \.self) { value in
                        let isPicked = typedAmount == Money(dinars: value)
                        Button {
                            amountText = String(value)
                            amountFocused = false
                        } label: {
                            Text("\(value)")
                                .benahFont(.labelM)
                                .foregroundStyle(isPicked ? Color.benah.textOnBrand : Color.benah.textPrimary)
                                .padding(.horizontal, Space.s16)
                                .padding(.vertical, Space.s8)
                                .background(isPicked ? Color.benah.brandNavy : Color.clear, in: Capsule())
                                .overlay { Capsule().strokeBorder(isPicked ? Color.clear : Color.benah.borderStrong) }
                                .largeTapArea()
                        }
                        .accessibilityLabel("BHD \(value)")
                    }
                }
                .padding(.top, Space.s4)
            }
            .animation(.easeOut(duration: 0.2), value: amountIssue)

            // Members
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Members").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text("Runs \(memberCount) months").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                CompactStepper(value: $memberCount, range: minMembers...JamiyaRules.maxMembers, label: "Members")
            }
            .padding(.vertical, Space.s12)
            .overlay(alignment: .top) { Divider() }
            .overlay(alignment: .bottom) { Divider() }

            // Payout (only for an amount in range)
            if let payout {
                HStack(spacing: Space.s12) {
                    BenahIconView(.jamiya, size: 22)
                        .foregroundStyle(Color.benah.jamiya)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSurface, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(amountMode == .monthly ? "Each member gets" : "Each member pays")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                        Text(amountMode == .monthly ? payout.formatted() : (monthly ?? .zero).formatted())
                            .benahFont(.amountM)
                            .foregroundStyle(Color.benah.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(resultNote(payout: payout))
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(Space.s16)
                .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Under the result. When the payout doesn't divide evenly, it says the exact payout.
    private func resultNote(payout: Money) -> String {
        if amountMode == .monthly { return "on their turn" }
        return payout == typedAmount ? "every month" : "every month · payout \(payout.formatted())"
    }

    /// "Monthly amount | Payout amount"
    private var amountModePicker: some View {
        HStack(spacing: 0) {
            ForEach(AmountMode.allCases, id: \.self) { mode in
                let isSelected = amountMode == mode
                Button { switchMode(to: mode) } label: {
                    Text(mode.title)
                        .benahFont(.labelM)
                        .foregroundStyle(isSelected ? Color.benah.textOnBrand : Color.benah.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(isSelected ? Color.benah.jamiyaSolid : Color.clear, in: Capsule())
                        .largeTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(Space.s4)
        .background(Color.benah.bgSunken, in: Capsule())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: amountMode)
    }

    /// Keeps only digits and one decimal point with at most 3 decimals.
    /// (Pasted text or an external keyboard could otherwise add letters.)
    static func cleanAmount(_ text: String) -> String {
        var result = ""
        var hasPoint = false
        var decimals = 0
        var wholeDigits = 0
        for character in text {
            if character.isASCII && character.isNumber {
                if hasPoint {
                    guard decimals < 3 else { continue }
                    decimals += 1
                } else {
                    // At most 6 digits (999,999): enough to show "too high", and a huge
                    // number can't overflow when it's multiplied by the members.
                    guard wholeDigits < 6 else { continue }
                    wholeDigits += 1
                }
                result.append(character)
            } else if (character == "." || character == ",") && !hasPoint {
                hasPoint = true
                result.append(".")
            }
        }
        return result
    }

    // MARK: - Step 3 · Start date (just a calendar)

    /// Tomorrow at the earliest (also when picking a new date): never the day it's set up.
    private var earliestStart: Date { Jamiya.defaultStartDate() }
    /// The start date is saved as the very start (00:00 Bahrain) of the chosen day.
    private var startDay: Date { BenahTime.startOfDay(startDate) }

    private var startDateStep: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Start date")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            DatePicker("Start date", selection: $startDate, in: earliestStart..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Color.benah.jamiyaSolid)
                // Show and pick days in Bahrain time, whatever zone the phone is in.
                .environment(\.timeZone, BenahTime.timeZone)
                .environment(\.calendar, BenahTime.calendar)
            Text(scheduleLine)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
    }

    private var scheduleLine: String {
        let day = BenahTime.calendar.component(.day, from: startDay)
        let last = lastPayout.formatted(Date.FormatStyle.dateTime.month(.abbreviated).year().inBahrain)
        return "Payments and payouts on day \(day) of each month · last one \(last)"
    }

    private var lastPayout: Date {
        BenahTime.calendar.date(byAdding: .month, value: memberCount - 1, to: startDay) ?? startDay
    }

    // MARK: - Step 4 · Invite (creating only)

    private var invite: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Invite members")
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(1 + invitees.count) of \(memberCount)")
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textSecondary)
                    .accessibilityLabel("\(1 + invitees.count) of \(memberCount) members")
            }
            PeoplePicker(selected: $invitees, placesLeft: memberCount - 1, showsMe: true, fullNames: true,
                         groupPicks: $groupPicks)
        }
    }

    // MARK: - Navigation

    private func loadEditing() {
        guard let editing, !didLoad else { return }
        didLoad = true
        step = isDateOnly ? 3 : startStep
        name = editing.name
        details = editing.description
        memberCount = editing.memberCount
        amountText = editing.monthlyContribution.jamiyaFieldText
        if let date = editing.startDate { startDate = max(date, earliestStart) }
    }

    /// Checks the current step. Shows the errors if something's missing.
    private func validate(_ current: Int) -> Bool {
        switch current {
        case 1:
            guard JamiyaRules.nameProblem(name, original: editing?.name) == nil else { showErrors = true; return false }
        case 2:
            guard amountProblem == nil else {
                showErrors = true
                toasts.show("Fix the highlighted amount to continue", tone: .danger, reduceMotion: reduceMotion)
                return false
            }
        default: break
        }
        showErrors = false
        return true
    }

    private func next() async {
        guard validate(step) else { return }
        if step == lastStep {
            if isEditing {
                if lostTurnNames.isEmpty { await save() } else { confirmLostTurns = true }
            } else if invitees.count > memberCount - 1 {
                toasts.show("You picked more people than there are places", tone: .danger, reduceMotion: reduceMotion)
            } else {
                // The rules are accepted once per account.
                if session.hasAcceptedTerms(for: .jamiya) { await save() } else { showAgreement = true }
            }
        } else {
            withAnimation { step = min(step + 1, lastStep) }
        }
    }

    /// Who loses their turn if the places go down (before the start).
    private var lostTurnNames: [String] {
        guard let editing, memberCount < editing.memberCount else { return [] }
        return editing.turnsLost(ifSize: memberCount).map { $0 == session.currentUser?.id ? "You" : MemberNames.shared.firstName($0) }
    }

    private var lostTurnsTitle: String {
        let n = lostTurnNames.count
        return n == 1 ? "1 member will need a new turn" : "\(n) members will need a new turn"
    }

    private func save() async {
        guard !isSaving, let me = session.currentUser, let monthly, validate(1), validate(2) else { return }
        // Stays on once saved, while this closes: a second tap never creates it twice.
        isSaving = true
        let service = JamiyaService(store: session.store, me: me)
        let cleanName = name.trimmingCharacters(in: .whitespaces)
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let editing {
                try await service.updateDetails(editing.id, name: isDateOnly ? editing.name : cleanName,
                                                description: isDateOnly ? editing.description : cleanDetails,
                                                memberCount: memberCount, monthly: isDateOnly ? editing.monthlyContribution : monthly,
                                                startDate: startDay)
                toasts.show("Changes saved", tone: .success, reduceMotion: reduceMotion)
            } else {
                let jamiya = try await service.create(name: cleanName, description: cleanDetails,
                                                      memberCount: memberCount, monthly: monthly,
                                                      startDate: startDay)
                if !invitees.isEmpty {
                    try? await service.invite(Array(invitees), to: jamiya.id)
                }
                toasts.show(invitees.isEmpty
                            ? "\(jamiya.name) created. Share the join code to invite people."
                            : "\(jamiya.name) created and \(invitees.count) invitation\(invitees.count == 1 ? "" : "s") sent.",
                            tone: .success, reduceMotion: reduceMotion)
                onCreated(jamiya.id)
                Task { await askForNotificationsAtMeaningfulMoment(session) }
            }
            dismiss()
        } catch {
            isSaving = false
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

/// Small − 8 + control for a row.
struct CompactStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let label: String

    var body: some View {
        HStack(spacing: Space.s12) {
            button(.minus, enabled: value > range.lowerBound) { value -= 1 }
            Text("\(value)")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(minWidth: 28)
                .contentTransition(.numericText())
            button(.plus, enabled: value < range.upperBound) { value += 1 }
        }
        .onChange(of: range) { _, newRange in
            value = min(max(value, newRange.lowerBound), newRange.upperBound)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }

    private func button(_ icon: BenahIcon, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            BenahIconView(icon, size: 16)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1))
                .largeTapArea()
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
