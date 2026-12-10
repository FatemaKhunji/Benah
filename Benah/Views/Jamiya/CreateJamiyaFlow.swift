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
    /// Called with the new Jam'iya's id so the list can open it.
    var onCreated: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 1
    @State private var name = ""
    @State private var details = ""
    @State private var memberCount = 8
    @State private var amountText = "50"
    @FocusState private var amountFocused: Bool
    @State private var showErrors = false
    @State private var isSaving = false
    /// People to invite as soon as the Jam'iya is created (step 3).
    @State private var invitees: Set<String> = []
    /// First payment and payout day. Default: today in Bahrain, so the calendar opens on
    /// the current month with today picked (it used to add a month and open on next month).
    @State private var startDate: Date = Jamiya.defaultStartDate()
    @State private var didLoad = false
    @State private var showAgreement = false

    private var isEditing: Bool { editing != nil }
    /// Creating: name, amounts, invite. Editing: name, amounts.
    private var lastStep: Int { isEditing ? 3 : 4 }
    private var minMembers: Int { editing?.minimumMemberCount ?? JamiyaRules.minMembers }

    // MARK: Calculator

    private var typedAmount: Money? { Money.parse(amountText) }

    /// What each member pays a month (what was typed).
    private var monthly: Money? { typedAmount }

    /// Only for a valid amount, so BHD 1 never shows a payout.
    private var payout: Money? { amountProblem == nil ? monthly.map { $0 * memberCount } : nil }

    /// The allowed range is always on screen; it turns red when the amount is outside it:
    /// right away when it's too high, and once the user stops typing when it's too low.
    private var rangeIsWrong: Bool {
        guard let monthly else { return false }
        if monthly > JamiyaRules.maxMonthly { return true }
        return monthly < JamiyaRules.minMonthly && (!amountFocused || showErrors)
    }

    private var nameError: String? {
        showErrors && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Give your Jam'iya a name" : nil
    }

    private var amountProblem: String? {
        guard let monthly else { return "Enter an amount, e.g. 50.000" }
        if monthly < JamiyaRules.minMonthly { return "Each member must pay at least \(JamiyaRules.minMonthly.formatted()) a month" }
        if monthly > JamiyaRules.maxMonthly { return "Each member can pay at most \(JamiyaRules.maxMonthly.formatted()) a month" }
        return nil
    }

    /// Shown after Continue, or as soon as the user leaves the amount field with something typed
    /// (not while typing, so "1" on the way to "100" doesn't flash an error).
    private var amountError: String? {
        let leftFieldWithAmount = !amountFocused && !amountText.isEmpty
        return (showErrors || leftFieldWithAmount) ? amountProblem : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    if !isEditing {
                        StepProgressHeader(step: step, total: 4, label: ["Basics", "Amount", "Start date", "Invite"][step - 1])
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
            .navigationTitle(isEditing ? "Edit Jam'iya" : "New Jam'iya")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == 1 {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    } else {
                        Button { withAnimation { step -= 1 } } label: { BenahIconView(.back, size: 18) }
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
            // Pressing Create Jam'iya asks for contacts once (the native iOS prompt), so the
            // Invite step can list them. Already answered: nothing is asked again.
            .task { if !isEditing { await PhoneContacts.requestAccessIfNeeded() } }
            .sheet(isPresented: $showAgreement) {
                JamiyaTermsSheet(purpose: .create) { Task { await save() } }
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
                          isRequired: true, error: nameError, maxLength: JamiyaRules.nameLimit, singleLine: true)
            BenahTextArea(label: "Description (optional)", text: $details,
                          placeholder: "e.g. Family savings",
                          maxLength: JamiyaRules.descriptionLimit)
        }
    }

    // MARK: - Step 2 · Calculator

    /// One question, one big number, a quiet members row and a one-line result.
    private var calculator: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            Text("Monthly contribution")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            // Big amount, typed straight on the screen
            VStack(spacing: Space.s4) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s8) {
                    Text("BHD")
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textSecondary)
                    TextField("50", text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($amountFocused)
                        .benahFont(.amountXL)
                        .foregroundStyle(Color.benah.textPrimary)
                        .tint(Color.benah.jamiyaSolid)
                        .multilineTextAlignment(.center)
                        .fixedSize()
                        .accessibilityLabel("Monthly amount in Bahraini dinars")
                        .onChange(of: amountText) { _, newValue in
                            let cleaned = Self.cleanAmount(newValue)
                            if cleaned != newValue { amountText = cleaned }
                        }
                }
                Text("per member")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                Text("From BHD 10 to BHD 10,000")
                    .benahFont(.caption)
                    .foregroundStyle(rangeIsWrong ? Color.benah.danger : Color.benah.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s8)
            .contentShape(Rectangle())
            .onTapGesture { amountFocused = true }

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

            // Result in one line
            HStack(spacing: Space.s12) {
                BenahIconView(.jamiya, size: 20).foregroundStyle(Color.benah.jamiya)
                if let payout {
                    Text("Each member gets **\(payout.formatted())** on their turn")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                } else {
                    Text(monthly == nil ? "Enter an amount to see the payout"
                                        : "Enter an amount in the range to see the payout")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s16)
            .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .accessibilityElement(children: .combine)

            if let amountError {
                Text(amountError)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { amountFocused = false }
            }
        }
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

    /// Today is allowed: a full group whose start date is today starts as soon as a member opens it.
    private var earliestStart: Date { BenahTime.today }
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
            PeoplePicker(selected: $invitees, placesLeft: memberCount - 1, showsMe: true)
        }
    }

    // MARK: - Navigation

    private func loadEditing() {
        guard let editing, !didLoad else { return }
        didLoad = true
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
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { showErrors = true; return false }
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
                await save()
            } else if invitees.count > memberCount - 1 {
                toasts.show("You picked more people than there are places", tone: .danger, reduceMotion: reduceMotion)
            } else {
                showAgreement = true // a new Jam'iya needs the host to agree to the terms first
            }
        } else {
            withAnimation { step += 1 }
        }
    }

    private func save() async {
        guard let me = session.currentUser, let monthly, validate(1), validate(2) else { return }
        isSaving = true
        defer { isSaving = false }
        let service = JamiyaService(store: session.store, me: me)
        let cleanName = name.trimmingCharacters(in: .whitespaces)
        let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let editing {
                try await service.updateDetails(editing.id, name: cleanName, description: cleanDetails,
                                                memberCount: memberCount, monthly: monthly, startDate: startDay)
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
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
