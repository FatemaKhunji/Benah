// NoteField.swift
// Sarah Aljannusani (29 Dec): a note box that doesn't look like plain text. A coloured icon on
// the left (the colour of what's being done: navy, amber for a warning, red for a restriction)
// and room to write. Used for admin notes and messages, and "Tell us more" in Report a problem.

import SwiftUI

struct NoteField: View {
    let placeholder: String
    @Binding var text: String
    var icon = "square.and.pencil"
    var color = Color.benah.brandNavy
    var tint = Color.benah.brandNavyTint

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint)
                .frame(width: 36, height: 36)
                .overlay { Image(systemName: icon).foregroundStyle(color) }
                .accessibilityHidden(true)
            TextField(placeholder, text: $text, axis: .vertical)
                .benahFont(.bodyM)
                .lineLimit(3...6)
                .padding(.top, 7)
        }
        .padding(.vertical, Space.s4)
    }
}
