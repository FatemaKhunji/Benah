// LammahAddPlaceSheet.swift
// Figma: Venue-AddAPlace, Venue-SuggestAPlace (_GhufranShehab_202406259)
// Task: L7 · Places
//
// A sheet to add a place (the host) or suggest one (a member). It only collects the
// details and hands a Venue back through `onSave`; LammahVenueView saves it with
// LammahService.addVenue. The "This place costs money" fields work like the ones in
// CreateLammahFlow.

import SwiftUI

struct LammahAddPlaceSheet: View {
    /// A member suggesting a place (the host sees who suggested it) instead of the host adding one.
    var isSuggestion: Bool = false
    /// Saves the place. Throwing keeps the sheet open and shows the error.
    let onSave: (Venue) async throws -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var mapLink = ""
    @State private var area = ""
    @State private var notes = ""
    @State private var costsMoney = false
    @State private var priceText = ""
    @State private var depositText = ""
    @State private var depositDeadline: Date = BenahTime.today
    @State private var insuranceText = ""
    @State private var split: VenueCost.Split = .equal
    @State private var showErrors = false
    @State private var isSaving = false

    private var price: Money? { Money.parse(priceText) }
    private var deposit: Money? { Money.parse(depositText) }
    private var insurance: Money? { Money.parse(insuranceText) }

    private var nameError: String? {
        showErrors && name.trimmingCharacters(in: .whitespaces).isEmpty ? "Give the place a name" : nil
    }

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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text(isSuggestion ? "Suggest a place" : "Add a place")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(isSuggestion
                         ? "The host will see your suggestion and can add it to the vote."
                         : "Everyone will be able to vote on the places you add.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)

                    BenahTextArea(label: "Place name", text: $name, placeholder: "e.g. Al Rawda Winter Camp",
                                  isRequired: true, error: nameError, maxLength: LammahRules.placeNameLimit,
                                  showsCounter: false, singleLine: true)
                    BenahTextField(label: "Map link (optional)", text: $mapLink, placeholder: "maps.app.goo.gl/…",
                                   helper: "So everyone can find it.", keyboard: .URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    BenahTextArea(label: "Area (optional)", text: $area, placeholder: "e.g. Sakhir",
                                  maxLength: 40, showsCounter: false, singleLine: true)
                    BenahTextArea(label: "Notes (optional)", text: $notes,
                                  placeholder: "e.g. Fits 20 people, has a kitchen.",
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
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s16)
                .padding(.bottom, Space.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .benahScreenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                BottomActionBar {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView().tint(Color.benah.textOnBrand)
                        } else {
                            Text(isSuggestion ? "Suggest place" : "Add place")
                        }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(isSaving)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .toastHost()
    }

    private var costFields: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            moneyField("Venue price", text: $priceText, isRequired: true, error: priceError)
            moneyField("Booking deposit (optional)", text: $depositText, error: depositError,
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
            moneyField("Insurance (optional)", text: $insuranceText, error: insuranceError,
                       helper: "Held for damage and returned after the Lammah.")

            Text("How should it be split?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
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
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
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

    private func save() async {
        showErrors = true
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var cost: VenueCost?
        if costsMoney {
            guard let price, depositError == nil, insuranceError == nil else { return }
            cost = VenueCost(price: price, deposit: deposit,
                             depositDeadline: deposit == nil ? nil : BenahTime.startOfDay(depositDeadline),
                             insurance: insurance, split: split)
        }
        guard let me = session.currentUser else { return }
        let venue = Venue(id: session.store.newId(), name: trimmed,
                          mapLink: mapLink.trimmingCharacters(in: .whitespaces),
                          area: area.trimmingCharacters(in: .whitespaces),
                          notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                          suggestedBy: me.id, cost: cost)
        isSaving = true
        defer { isSaving = false }
        do {
            try await onSave(venue)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
