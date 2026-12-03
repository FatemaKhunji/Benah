// CreateJamiyaFlow.swift
// Figma: Create-NameDescription, Calculator-MembersMonthly, Calculator-PayoutMembers,
//        Calculator-ValidationErrors, FixTheHighlightedAmountToContinue, ReviewTerms
//        (all _FatimaAlrafaei_202406461)
// Task: J2 · Create Jam'iya & calculator
//
// Step 1 name · Step 2 calculator · Step 3 review. Step 4 (invite) is the host's
// waiting room, which opens right after the Jam'iya is created.
//
// The same screens are used to EDIT a Jam'iya before it starts (pass `editing`).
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

    enum Mode { case monthlyToPayout, payoutToMonthly }

    @State private var step = 1
    @State private var name = ""
    @State private var details = ""
    @State private var mode: Mode = .monthlyToPayout
    @State private var memberCount = 8
    @State private var amountText = "50.000"
    @State private var showErrors = false
    @State private var isSaving = false
    /// True when the person tapped "Edit" on the review: the button goes straight back to the review.
    @State private var returnToReview = false
    @State private var didLoad = false

    private var isEditing: Bool { editing != nil }
    private var minMembers: Int { editing?.minimumMemberCount ?? JamiyaRules.minMembers }

    // MARK: Calculator

    private var typedAmount: Money? { Money.parse(amountText) }

    private var monthly: Money? {
        guard let typedAmount else { return nil }
        switch mode {
        case .monthlyToPayout: return typedAmount
        case .payoutToMonthly:
            return Money(fils: Int((Double(typedAmount.fils) / Double(memberCount)).rounded()))
        }
    }

    private var payout: Money? { monthly.map { $0 * memberCount } }

    private var nameError: String? {
        showErrors && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Give your Jam'iya a name" : nil
    }

    private var amountProblem: String? {
        guard let monthly else { return "Enter an amount, e.g. 50.000" }
        if monthly < JamiyaRules.minMonthly { return "Each member must pay at least \(JamiyaRules.minMonthly.formatted()) a month" }
        if monthly > JamiyaRules.maxMonthly { return "Each member can pay at most \(JamiyaRules.maxMonthly.formatted()) a month" }
        return nil
    }

    private var amountError: String? { showErrors ? amountProblem : nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    if !isEditing {
                        StepProgressHeader(step: step, total: 4, label: ["Basics", "Calculator", "Review"][step - 1])
                    }
                    switch step {
                    case 1: basics
                    case 2: calculator
                    default: review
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
                    if step == 1 && !returnToReview {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    } else {
                        Button { goBack() } label: { BenahIconView(.back, size: 18) }
                            .accessibilityLabel("Back")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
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
        }
        .toastHost()
    }

    private var nextTitle: String {
        if step == 3 { return isEditing ? "Save changes" : "Create Jam'iya" }
        if returnToReview { return "Back to review" }
        return step == 1 ? "Next" : "Continue"
    }

    // MARK: - Step 1 · Basics

    private var basics: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text(isEditing ? "Name and description" : "Name your Jam'iya")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            BenahTextArea(label: "Jam'iya name", text: $name, placeholder: "Family Circle",
                          isRequired: true, error: nameError, maxLength: JamiyaRules.nameLimit, singleLine: true)
            BenahTextArea(label: "Description (optional)", text: $details,
                          placeholder: "Monthly savings for the Ahmed family",
                          maxLength: JamiyaRules.descriptionLimit)
        }
    }

    // MARK: - Step 2 · Calculator

    private var calculator: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Work out the amounts")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Picker("Calculate", selection: $mode) {
                Text("Monthly → payout").tag(Mode.monthlyToPayout)
                Text("Payout → monthly").tag(Mode.payoutToMonthly)
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _, newMode in
                // Keep the numbers consistent when switching direction.
                if let monthly, let payout {
                    amountText = newMode == .monthlyToPayout ? monthly.plainText : payout.plainText
                }
            }

            Text(mode == .monthlyToPayout
                 ? "Enter how many people contribute and how much each pays per month. We'll calculate the payout each member receives on their turn."
                 : "Enter the payout you'd like each member to receive on their turn. We'll calculate how much everyone pays per month.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    Text("Contributing members").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                    Text("*").benahFont(.labelM).foregroundStyle(Color.benah.danger).accessibilityHidden(true)
                }
                CountStepper(value: $memberCount, range: minMembers...JamiyaRules.maxMembers, label: "Contributing members")
                Text("Including you. Each member gets one turn, so it runs for \(memberCount) months. Tap the number to type it.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }

            BenahTextField(label: mode == .monthlyToPayout ? "Monthly contribution per member" : "Payout per turn",
                           text: $amountText, placeholder: "50.000", prefix: "BHD",
                           helper: "Numbers only, up to 3 decimals, e.g. 50.000", isRequired: true,
                           error: amountError, keyboard: .decimalPad)
                .onChange(of: amountText) { _, newValue in
                    let cleaned = Self.cleanAmount(newValue)
                    if cleaned != newValue { amountText = cleaned }
                }

            resultCard
        }
    }

    /// Keeps only digits and one decimal point with at most 3 decimals.
    /// (Pasted text or an external keyboard could otherwise add letters.)
    static func cleanAmount(_ text: String) -> String {
        var result = ""
        var hasPoint = false
        var decimals = 0
        for character in text {
            if character.isASCII && character.isNumber {
                if hasPoint {
                    guard decimals < 3 else { continue }
                    decimals += 1
                }
                result.append(character)
            } else if (character == "." || character == ",") && !hasPoint {
                hasPoint = true
                result.append(".")
            }
        }
        return result
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            if let monthly, let payout {
                Text(mode == .monthlyToPayout ? "Expected payout per turn" : "Monthly contribution per member")
                    .benahFont(.overline)
                    .foregroundStyle(Color.benah.jamiya)
                Text((mode == .monthlyToPayout ? payout : monthly).formatted())
                    .benahFont(.amountXL)
                    .foregroundStyle(Color.benah.textPrimary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if mode == .payoutToMonthly && payout != typedAmount {
                    Text("Rounded to the nearest fils, so each payout is \(payout.formatted()).")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            } else {
                Text("Add members and an amount to see the result.")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .padding(Space.s20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Step 3 · Review

    private var review: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text(isEditing ? "Review your changes" : "Review your Jam'iya")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(alignment: .top, spacing: Space.s12) {
                    JamiyaIconTile()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                        if !details.isEmpty {
                            Text(details).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    editButton(step: 1, label: "Edit name and description")
                }
                Divider()
                HStack {
                    Text("Amounts").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                    Spacer()
                    editButton(step: 2, label: "Edit amounts")
                }
                InfoRow(label: "Frequency", value: "Monthly")
                InfoRow(label: "Contributing members", value: "\(memberCount) (including you)")
                InfoRow(label: "Monthly contribution", value: monthly?.formatted() ?? "–")
                InfoRow(label: "Expected payout per turn", value: payout?.formatted() ?? "–")
                InfoRow(label: "Runs for", value: "\(memberCount) months")
                InfoRow(label: "Payment day", value: "Same day as each payout")
                InfoRow(label: "Start date", value: editing?.startDate?.benahDay ?? "You pick it when everyone is in")
            }
            .benahCard()

            if !isEditing {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("How it works").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    ForEach(Array(howItWorks.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .top, spacing: Space.s12) {
                            Text("\(index + 1)")
                                .benahFont(.captionStrong)
                                .foregroundStyle(Color.benah.jamiya)
                                .frame(width: 24, height: 24)
                                .background(Color.benah.jamiyaTint, in: Circle())
                            Text(line).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                        }
                    }
                }
                .benahCard()
            }
        }
    }

    private func editButton(step target: Int, label: String) -> some View {
        Button("Edit") {
            returnToReview = true
            withAnimation { step = target }
        }
        .benahFont(.labelM)
        .foregroundStyle(Color.benah.brandNavy)
        .accessibilityLabel(label)
    }

    private var howItWorks: [String] {
        ["Invite members or share a join code.",
         "Each member chooses one free turn.",
         "Once all \(memberCount) turns are taken, you pick the start date.",
         "You can edit the details any time before it starts.",
         "Members can swap turns with each other, no host approval needed."]
    }

    // MARK: - Navigation

    private func loadEditing() {
        guard let editing, !didLoad else { return }
        didLoad = true
        name = editing.name
        details = editing.description
        memberCount = editing.memberCount
        amountText = editing.monthlyContribution.plainText
        step = 3 // open on the review, edit only what's needed
    }

    private func goBack() {
        if returnToReview {
            if validate(step) {
                returnToReview = false
                withAnimation { step = 3 }
            }
        } else {
            withAnimation { step -= 1 }
        }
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
        if step == 3 {
            await save()
        } else if returnToReview {
            returnToReview = false
            withAnimation { step = 3 }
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
                                                memberCount: memberCount, monthly: monthly)
                toasts.show("Changes saved", tone: .success, reduceMotion: reduceMotion)
            } else {
                let jamiya = try await service.create(name: cleanName, description: cleanDetails,
                                                      memberCount: memberCount, monthly: monthly)
                toasts.show("\(jamiya.name) created. Now invite your members.", tone: .success, reduceMotion: reduceMotion)
                onCreated(jamiya.id)
            }
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

/// − 8 + control. The number itself can be tapped and typed, for large groups.
struct CountStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let label: String

    @State private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        HStack {
            stepButton(.minus, enabled: value > range.lowerBound) { set(value - 1) }
            TextField("", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .focused($isTyping)
                .onChange(of: text) { _, newValue in
                    let digits = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(3))
                    if digits != newValue { text = digits }
                }
                .onChange(of: isTyping) { _, typing in
                    if !typing { commit() }
                }
                .onSubmit { commit() }
                .accessibilityLabel(label)
            stepButton(.plus, enabled: value < range.upperBound) { set(value + 1) }
        }
        .padding(6)
        .frame(height: 52)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .strokeBorder(isTyping ? Color.benah.brandNavy : Color.benah.borderStrong, lineWidth: isTyping ? 2 : 1)
        }
        .toolbar {
            if isTyping {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
        }
        .onAppear { text = "\(value)" }
        .onChange(of: value) { _, newValue in
            if !isTyping { text = "\(newValue)" }
        }
        .onChange(of: range) { _, newRange in
            if !newRange.contains(value) { set(value) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + 1)
            case .decrement: set(value - 1)
            @unknown default: break
            }
        }
    }

    private func set(_ newValue: Int) {
        value = min(max(newValue, range.lowerBound), range.upperBound)
        text = "\(value)"
    }

    private func commit() {
        set(Int(text) ?? value)
    }

    private func stepButton(_ icon: BenahIcon, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BenahIconView(icon, size: 18)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: 40, height: 40)
                .background(Color.benah.bgSunken, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(icon == .minus ? "Fewer members" : "More members")
    }
}

#Preview {
    CreateJamiyaFlow()
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
