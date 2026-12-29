// AdminHeader.swift
// The same top of the screen as the member tabs (Jam'iya, Lammah, Qattah, Profile):
// a small coloured line and a big title inside the page, with no bar above it.
// Plus the search field the admin lists use (the member tabs search the same way).

import SwiftUI

struct AdminHeader: View {
    let overline: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(overline)
                .benahFont(.overline)
                .foregroundStyle(Color.benah.brandNavy)
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// An AdminHeader as the first row of an inset-grouped List (like ProfileView).
    func adminListHeaderRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Space.s16, leading: Space.s4, bottom: 0, trailing: Space.s4))
    }
}

extension View {
    /// The admin search (navy tint), pinned at the top: it stays while the page scrolls.
    /// Used by Accounts, Groups and the action log.
    func adminPinnedSearch(text: Binding<String>, prompt: String) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            AdminSearchField(text: text, prompt: prompt)
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s8)
                .background(Color.benah.bgCanvas)
        }
    }
}

/// A rounded search field inside the page (a hidden bar can't hold .searchable).
struct AdminSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: Space.s8) {
            BenahIconView(.search, size: 16)
                .foregroundStyle(Color.benah.textSecondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    BenahIconView(.close, size: 14).foregroundStyle(Color.benah.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, 10)
        .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
