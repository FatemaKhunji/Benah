// MuteMark.swift
// The crossed bell right after a group's name, while I have that group muted (its ⋯ menu → Mute).
// The same in a Jam'iya, a Qattah and a Lammah: on their cards and on Home, not on the open page.
// In a Jam'iya I host, it comes after the host mark.
//
// It takes its group's colour (`Module.muteMarkColor`) and stands as tall as the name's capitals.
//
// 📘 Learning note: why the bell has a smaller font than the name
// An SF Symbol's bell is about as tall as its whole font size, but a capital letter is only about
// three quarters of it. So the bell gets three quarters of the name's size to look equally tall.

import SwiftUI

extension Module {
    /// In a Jam'iya, the same purple as the host mark.
    var muteMarkColor: Color { self == .jamiya ? JamiyaCardColor.host : color }
}

/// For a name on one line: the bell keeps its place when a long name is cut.
struct MuteMark: View {
    let groupId: String
    /// The name's text style.
    let style: BenahTextStyle
    let color: Color

    /// Optional: a card drawn without a signed-in account simply has no mark.
    @Environment(AppSession.self) private var session: AppSession?

    var body: some View {
        if session?.currentUser?.hasMuted(groupId) == true { MuteMarkIcon(style: style, color: color) }
    }
}

/// The bell itself, for a view that already knows the group is muted.
struct MuteMarkIcon: View {
    let style: BenahTextStyle
    let color: Color

    var body: some View {
        Image(systemName: "bell.slash")
            .font(Self.markFont(style))
            .imageScale(.medium)
            .foregroundStyle(color)
            .accessibilityLabel("Muted")
    }

    /// Inside a name that can take two lines. The space doesn't break, so it stays with the last word.
    static func text(style: BenahTextStyle, color: Color) -> Text {
        Text("\u{00A0}") + Text(Image(systemName: "bell.slash"))
            .font(markFont(style))
            .foregroundStyle(color)
            // Up a little, to the middle of the capitals.
            .baselineOffset(style.size * 0.06)
            .accessibilityLabel(Text("Muted"))
    }

    private static func markFont(_ style: BenahTextStyle) -> Font {
        .custom(style.fontName, size: style.size * 0.75, relativeTo: style.relativeTo).weight(.semibold)
    }
}

/// A name that can take two lines, with the bell right after its last word.
struct NameWithMuteMark: View {
    let name: String
    let groupId: String
    let style: BenahTextStyle
    let color: Color

    @Environment(AppSession.self) private var session: AppSession?
    private var isMuted: Bool { session?.currentUser?.hasMuted(groupId) ?? false }

    var body: some View {
        (isMuted ? Text(name) + MuteMarkIcon.text(style: style, color: color) : Text(name))
            .benahFont(style)
    }
}
