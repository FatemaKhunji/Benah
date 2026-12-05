// QattahPeoplePicker.swift
// Choosing who is in a Qattah (Ghufran Shehab, change note 1).
// Same look as the Jam'iya "Invite members" step: picked faces with "You" first,
// a "Search name or number" field, and everyone A–Z under letter headings.

import SwiftUI

struct QattahPeoplePicker: View {
    let users: [AppUser]
    @Binding var selected: Set<String>
    let myInitials: String

    @State private var search = ""

    private var filtered: [AppUser] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return users }
        let digits = query.filter(\.isNumber)
        return users.filter {
            $0.fullName.lowercased().contains(query) || (!digits.isEmpty && $0.phone.contains(digits))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            pickedFaces
            searchBar
            if filtered.isEmpty {
                Text("No one matches \"\(search)\".")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            } else {
                alphabetical
            }
        }
    }

    // MARK: Picked faces ("You" first; tap a face to remove it)

    private var pickedFaces: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Space.s12) {
                face(initials: myInitials, name: "You", removable: false)
                ForEach(users.filter { selected.contains($0.id) }) { user in
                    Button {
                        withAnimation(.snappy) { _ = selected.remove(user.id) }
                    } label: {
                        face(initials: user.initials, name: user.firstName, removable: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(user.firstName)")
                }
            }
            .padding(.top, 4)
        }
    }

    private func face(initials: String, name: String, removable: Bool) -> some View {
        VStack(spacing: 4) {
            AvatarView(initials: initials)
                .overlay(alignment: .topTrailing) {
                    if removable {
                        BenahIconView(.close, size: 8)
                            .foregroundStyle(Color.benah.bgSurface)
                            .frame(width: 16, height: 16)
                            .background(Color.benah.textSecondary, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
            Text(name)
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
                .lineLimit(1)
        }
        .frame(width: 52)
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: Space.s8) {
            BenahIconView(.search, size: 16).foregroundStyle(Color.benah.textTertiary)
            TextField("Search name or number", text: $search)
                .benahFont(.bodyM)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Search people")
            if !search.isEmpty {
                Button { search = "" } label: {
                    BenahIconView(.close, size: 14).foregroundStyle(Color.benah.textTertiary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Space.s12)
        .frame(height: 44)
        .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: A–Z list

    private var alphabetical: some View {
        let groups = Dictionary(grouping: filtered) { user -> String in
            let first = user.fullName.first.map { String($0).uppercased() } ?? "#"
            return first.first?.isLetter == true ? first : "#"
        }
        let letters = groups.keys.sorted { a, b in a == "#" ? false : (b == "#" ? true : a < b) }
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(letter)
                    .benahFont(.captionStrong)
                    .foregroundStyle(Color.benah.textTertiary)
                    .padding(.top, Space.s12)
                    .padding(.bottom, Space.s4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(groups[letter] ?? []) { user in
                    row(user)
                    Divider().padding(.leading, 52)
                }
            }
        }
    }

    private func row(_ user: AppUser) -> some View {
        let isOn = selected.contains(user.id)
        return Button {
            withAnimation(.snappy) {
                if isOn { selected.remove(user.id) } else { selected.insert(user.id) }
            }
        } label: {
            HStack(spacing: Space.s12) {
                AvatarView(initials: user.initials)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.fullName)
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(user.phone)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                ZStack {
                    if isOn {
                        Circle().fill(Color.benah.qattahSolid)
                        BenahIconView(.check, size: 12).foregroundStyle(Color.benah.textOnBrand)
                    } else {
                        Circle().strokeBorder(Color.benah.borderStrong, lineWidth: 1.5)
                    }
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
