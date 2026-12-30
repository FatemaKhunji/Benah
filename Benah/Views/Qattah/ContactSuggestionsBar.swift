// ContactSuggestionsBar.swift
// Contacts that fit what is being typed, in a row right above the keyboard. Tap one and its
// number goes in the field; nobody is added until "Add" is tapped.

import SwiftUI

/// What is typed in the number field, and the contacts to look in. The sheet keeps it, because
/// the bar is at the bottom of the sheet and the field is inside its scroll view.
@Observable
@MainActor
final class ContactSearch {
    var text = ""
    var isTyping = false
    private(set) var access = PhoneContacts.access
    /// Goes up when a contact is tapped: the field then closes the keyboard.
    private(set) var picks = 0
    private var contacts: [PhoneContact] = []
    private var isLoaded = false
    /// The contacts have been read, so "no contact fits" is true.
    private(set) var isReady = false

    var suggestions: [PhoneContact] {
        isTyping ? ContactSuggestions.matching(text, in: contacts) : []
    }

    /// iOS asks for permission once, and only when a name is typed: a number needs no contacts.
    func loadIfNeeded() async {
        access = PhoneContacts.access
        if access == .notAsked {
            guard NumberEntry.isName(text) else { return }
            access = await PhoneContacts.requestAccessIfNeeded()
        }
        guard !isLoaded, access == .allowed || access == .limited else { return }
        isLoaded = true
        contacts = await PhoneContacts.load()
        isReady = true
    }

    func pick(_ contact: PhoneContact) {
        text = contact.phone
        picks += 1
    }
}

private struct ContactSuggestionsBar: View {
    let search: ContactSearch

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s8) {
                ForEach(search.suggestions) { contact in
                    Button { search.pick(contact) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.name)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(PhoneFormat.typing(contact.phone))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        .lineLimit(1)
                        .frame(minWidth: 80, maxWidth: 200, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, Space.s12)
                        .background(Color.benah.qattahTint, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Puts the number in the field")
                }
            }
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s8)
        }
        .scrollIndicators(.hidden)
        .background(Color.benah.bgSurface)
        .overlay(alignment: .top) { Divider() }
    }
}

extension View {
    /// The contacts row at the bottom of a sheet: above the keyboard while it's open.
    func contactSuggestions(_ search: ContactSearch) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if !search.suggestions.isEmpty { ContactSuggestionsBar(search: search) }
        }
    }
}
