// LammahCostsSetupView.swift
// Figma: OptionalCostsSetup (_GhufranShehab_202406259)
// Task: L8 · Costs
//
// The host sets what the confirmed place costs and any extras (food, decorations…), and how
// the cost is shared. "Review shares" saves it and opens LammahCostBreakdownView.
// A free Lammah just turns the switch off.

import SwiftUI

struct LammahCostsSetupView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasCosts: Bool
    @State private var priceText: String
    @State private var depositText: String
    @State private var depositDeadline: Date
    @State private var insuranceText: String
    @State private var split: VenueCost.Split
    @State private var extras: [CostItem]

    @State private var extraTitle = ""
    @State private var extraAmountText = ""
    @State private var extraShared = true
    @State private var showErrors = false
    @State private var isSaving = false
    @State private var showBreakdown = false

    init(lammah: Lammah) {
        self.lammah = lammah
        let cost = lammah.confirmedVenue?.cost
        _hasCosts = State(initialValue: lammah.hasCosts)
        _priceText = State(initialValue: cost?.price.plainText ?? "")
        _depositText = State(initialValue: cost?.deposit?.plainText ?? "")
        _depositDeadline = State(initialValue: cost?.depositDeadline ?? BenahTime.today)
        _insuranceText = State(initialValue: cost?.insurance?.plainText ?? "")
        _split = State(initialValue: cost?.split ?? .equal)
        _extras = State(initialValue: lammah.optionalCosts)
    }

    /// The place's own price only makes sense once a place is confirmed.
    private var hasVenue: Bool { lammah.confirmedVenue != nil }

    private var price: Money? { Money.parse(priceText) }
    private var deposit: Money? { Money.parse(depositText) }
    private var insurance: Money? { Money.parse(insuranceText) }

    private var priceError: String? {
        guard showErrors, hasCosts, hasVenue else { return nil }
        return price == nil ? "Enter the venue price, e.g. 180.000" : nil
    }

    private var depositError: String? {
        guard showErrors, hasCosts, !depositText.isEmpty else { return nil }
        guard let deposit else { return "Enter an amount, e.g. 60.000" }
        if let price, deposit > price { return "The deposit can't be more than the venue price" }
        return nil
    }

    private var insuranceError: String? {
        guard showErrors, hasCosts, !insuranceText.isEmpty, insurance == nil else { return nil }
        return "Enter an amount, e.g. 80.000"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Toggle(isOn: $hasCosts.animation()) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This Lammah has costs").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text("Turn off for a free Lammah").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .toggleStyle(.benah)
                .benahCard()

                if hasCosts {
                    if hasVenue { venueFields }
                    extrasSection
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .scrollDismissesKeyboard(.interactively)
        .benahScreenBackground()
        .navigationTitle("Lammah costs")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving { ProgressView().tint(Color.benah.textOnBrand) }
                    else { Text(hasCosts ? "Review shares" : "Save as free") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isSaving)
            }
        }
        .navigationDestination(isPresented: $showBreakdown) {
            LammahCostBreakdownView(lammah: lammah)
        }
    }

    // MARK: - Place price

    private var venueFields: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            moneyField("Venue price", text: $priceText, isRequired: true, error: priceError)
            moneyField("Deposit target (optional)", text: $depositText, error: depositError,
                       helper: "Part of the venue price, collected early to book. Usually not refunded.")
            if deposit != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Deposit deadline").benahFont(.labelM).foregroundStyle(Color.benah.textSecondary)
                    DatePicker("Deposit deadline", selection: $depositDeadline, in: BenahTime.today...,
                               displayedComponents: .date)
                        .labelsHidden()
                        .tint(Color.benah.lammahSolid)
                        .environment(\.timeZone, BenahTime.timeZone)
                        .environment(\.calendar, BenahTime.calendar)
                }
            }
            moneyField("Insurance amount (optional)", text: $insuranceText, error: insuranceError,
                       helper: "Held for damage and returned after the Lammah.")

            Text("How should it be split?").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            Picker("How should it be split?", selection: $split) {
                Text("Equal").tag(VenueCost.Split.equal)
                Text("Weighted").tag(VenueCost.Split.weighted)
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: Space.s8) {
                if split == .equal {
                    Text("Everyone attending pays the same share.")
                        .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                } else {
                    InfoRow(label: "Adult", value: "1.0 share")
                    InfoRow(label: "Child (under 12)", value: "0.5 share")
                    Text("Weights apply per person attending.")
                        .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .benahCard()
        }
    }

    // MARK: - Extras

    private var extrasSection: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Extra costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            Text("Food, decorations or anything else. Shared costs are split between everyone coming; the other kind is paid only by people who opt in.")
                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)

            if !extras.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(extras.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: Space.s12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                                Text(item.isShared ? "Shared by everyone" : "Only people who opt in, each pays this")
                                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                            }
                            Spacer(minLength: Space.s8)
                            Text(item.amount.formatted()).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Button { extras.removeAll { $0.id == item.id } } label: {
                                BenahIconView(.trash, size: 16)
                                    .foregroundStyle(Color.benah.danger)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(item.title)")
                        }
                        .padding(.vertical, Space.s8)
                        .overlay(alignment: .bottom) { if index < extras.count - 1 { Divider() } }
                    }
                }
                .padding(.horizontal, Space.s16)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }

            VStack(alignment: .leading, spacing: Space.s12) {
                BenahTextArea(label: "Extra cost name", text: $extraTitle, placeholder: "e.g. Food",
                              maxLength: 40, showsCounter: false, singleLine: true)
                moneyField("Amount", text: $extraAmountText, error: nil)
                Toggle(isOn: $extraShared) {
                    Text("Shared by everyone").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                }
                .toggleStyle(.benah)
                Button("Add extra cost") { addExtra() }
                    .buttonStyle(.benah(.secondary))
                    .disabled(extras.count >= 12)
            }
            .benahCard()
        }
    }

    private func moneyField(_ label: String, text: Binding<String>, isRequired: Bool = false,
                            error: String?, helper: String? = nil) -> some View {
        BenahTextField(label: label, text: text, placeholder: "0.000", prefix: "BHD", helper: helper,
                       isRequired: isRequired, error: error, keyboard: .decimalPad)
            .onChange(of: text.wrappedValue) { _, newValue in
                let cleaned = CreateJamiyaFlow.cleanAmount(newValue)
                if cleaned != newValue { text.wrappedValue = cleaned }
            }
    }

    // MARK: - Actions

    private func addExtra() {
        let title = extraTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else {
            toasts.show("Give the extra cost a name.", tone: .danger, reduceMotion: reduceMotion)
            return
        }
        guard let amount = Money.parse(extraAmountText) else {
            toasts.show("Enter an amount, e.g. 25.000", tone: .danger, reduceMotion: reduceMotion)
            return
        }
        extras.append(CostItem(id: session.store.newId(), title: title, amount: amount, isShared: extraShared))
        extraTitle = ""
        extraAmountText = ""
        extraShared = true
    }

    private func save() async {
        showErrors = true
        var venueCost: VenueCost?
        if hasCosts && hasVenue {
            guard let price, depositError == nil, insuranceError == nil else { return }
            venueCost = VenueCost(price: price, deposit: deposit,
                                  depositDeadline: deposit == nil ? nil : BenahTime.startOfDay(depositDeadline),
                                  insurance: insurance, split: split)
        }
        if hasCosts && venueCost == nil && extras.isEmpty {
            toasts.show("Add the venue price or an extra cost, or turn costs off.", tone: .danger, reduceMotion: reduceMotion)
            return
        }
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me)
                .saveCosts(lammah.id, venueCost: hasCosts ? venueCost : nil, optionalCosts: hasCosts ? extras : [])
            if hasCosts {
                showBreakdown = true
            } else {
                toasts.show("Saved as a free Lammah.", tone: .success, reduceMotion: reduceMotion)
            }
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
