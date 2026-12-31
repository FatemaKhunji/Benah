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
        // The big title's letters are drawn a little tighter, so the first letter can lean
        // past its box; a few points of room stop the list row from cutting it (30 Dec, Sarah).
        .padding(.leading, 4)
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

/// The admin search (29 Dec, Sarah): it sits under the page's title, and once the page
/// scrolls past it, a copy stays pinned at the top so it's always there.
/// Used by Accounts, Groups and the action log.
struct AdminSearchRow: View {
    @Binding var text: String
    let prompt: String
    var suggestsNumbers = false
    /// Where the row is on screen, for the pinned copy.
    @Binding var y: CGFloat

    var body: some View {
        // The row settings come last, or the list draws its white box around the field.
        AdminSearchField(text: $text, prompt: prompt, suggestsNumbers: suggestsNumbers)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y = $0 }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: Space.s8, trailing: 2))
            .listRowSeparator(.hidden)
    }
}

extension View {
    /// The pinned copy of AdminSearchRow: shown once the row has gone up under the top.
    func adminStickySearch(text: Binding<String>, prompt: String, suggestsNumbers: Bool = false,
                           rowY: CGFloat) -> some View {
        modifier(AdminStickySearch(text: text, prompt: prompt, suggestsNumbers: suggestsNumbers, rowY: rowY))
    }
}

private struct AdminStickySearch: ViewModifier {
    @Binding var text: String
    let prompt: String
    let suggestsNumbers: Bool
    let rowY: CGFloat
    /// The top of the page on screen (just under the back button bar).
    @State private var top: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 0)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top = $0 }
                    if rowY < top {
                        AdminSearchField(text: $text, prompt: prompt, suggestsNumbers: suggestsNumbers)
                            .padding(.horizontal, Space.s16)
                            .padding(.top, Space.s4)
                            .padding(.bottom, Space.s8)
                            .background(Color.benah.bgCanvas)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: rowY < top)
            }
    }
}

/// A white, rounded search field inside the page (a hidden bar can't hold .searchable).
struct AdminSearchField: View {
    @Binding var text: String
    let prompt: String
    /// iOS suggests contacts' numbers above the keyboard while a name is typed.
    var suggestsNumbers = false

    var body: some View {
        HStack(spacing: Space.s8) {
            BenahIconView(.search, size: 16)
                .foregroundStyle(Color.benah.textSecondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(suggestsNumbers ? .telephoneNumber : nil)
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
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.benah.borderDefault, lineWidth: 1)
        }
    }
}
