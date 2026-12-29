// LammahEditPlacesView.swift
// Task: L7 · Change the places
//
// Host only, one page: the places in the vote are listed. Add or remove places (removing one
// that was in the vote is confirmed first), then the vote starts again straight away.
// The places counterpart of LammahEditDatesView.

import SwiftUI

struct LammahEditPlacesView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var places: [Venue] = []
    /// The places that were in the vote when the page opened.
    @State private var original: Set<String> = []
    /// A place from the vote the host wants to remove, waiting for "Remove" or "Keep it".
    @State private var placeToRemove: Venue?
    @State private var showAdd = false
    @State private var isSaving = false
    @State private var didLoad = false

    private var isUnchanged: Bool { Set(places.map(\.id)) == original }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text("Change the places")
                            .benahFont(.title1)
                            .foregroundStyle(Color.benah.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text("Add or remove places. With two or more, everyone votes again.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    VStack(spacing: Space.s12) {
                        ForEach(places) { place in row(place) }
                    }
                    Button { showAdd = true } label: {
                        HStack(spacing: Space.s8) {
                            BenahIconView(.plus, size: 16)
                            Text("Add a place")
                        }
                    }
                    .buttonStyle(.benah(.secondary))
                    .disabled(places.count >= 8 || isSaving)
                    if places.count < 2 {
                        Text(places.isEmpty ? "Keep at least one place." : "With one place there is no vote.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .benahScreenBackground()
            .navigationTitle(lammah.title)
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
                        if isSaving { ProgressView().tint(Color.benah.textOnBrand) } else { Text(places.count == 1 ? "Go with this place" : "Start the vote again") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(isUnchanged || !(1...8).contains(places.count) || isSaving)
                }
            }
            .sheet(isPresented: $showAdd) {
                LammahAddPlaceSheet(isSuggestion: false) { venue in places.append(venue) }
            }
            .alert("Remove \(placeToRemove?.name ?? "this place") from the vote?",
                   isPresented: Binding(get: { placeToRemove != nil }, set: { if !$0 { placeToRemove = nil } })) {
                Button("Remove", role: .destructive) {
                    if let place = placeToRemove { places.removeAll { $0.id == place.id } }
                    placeToRemove = nil
                }
                Button("Keep it", role: .cancel) { placeToRemove = nil }
            } message: {
                Text("Nobody will be able to vote for it.")
            }
        }
        .toastHost()
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            places = lammah.venues
            original = Set(places.map(\.id))
        }
    }

    private func row(_ place: Venue) -> some View {
        HStack(spacing: Space.s12) {
            LammahIconTile(icon: .pin)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                Text([place.lammahCostText, place.area].filter { !$0.isEmpty }.joined(separator: " · "))
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
            Spacer(minLength: Space.s8)
            Button {
                // A place from the vote is confirmed first; one just added goes straight away.
                if original.contains(place.id) { placeToRemove = place }
                else { places.removeAll { $0.id == place.id } }
            } label: {
                BenahIconView(.trash, size: 16)
                    .foregroundStyle(Color.benah.danger)
                    .frame(width: 36, height: 36)
                    .background(Color.benah.dangerTint, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving)
            .accessibilityLabel("Remove \(place.name)")
        }
        .benahCard()
    }

    private func save() async {
        guard let me = session.currentUser else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await LammahService(store: session.store, me: me).editVenues(lammah.id, venues: places)
            toasts.show(places.count == 1 ? "Place confirmed. Everyone has been told." : "The new vote is open. Everyone has been told.", tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
