// MuteMark.swift
// The crossed bell right after a group's name, while I have that group muted (its ⋯ menu → Mute).
// The same in a Jam'iya, a Qattah and a Lammah: on their cards and on Home, not on the open page.
// On a group I host, it comes after the host mark.
//
// It takes its group's colour (`Module.muteMarkColor`). On the cards of the three tabs it is as tall
// as the host mark. On Home, where there is no host mark, it is as tall as the name's capitals.
//
// 📘 Learning note: two icons that look the same size
// The host mark's picture is 22 points, but its drawing leaves some of that empty: the person is
// about 17 points tall. An SF Symbol's bell is about as tall as its font size, so 17 matches it.

import SwiftUI

extension Module {
    /// In a Jam'iya, the same purple as the host mark.
    var muteMarkColor: Color { self == .jamiya ? JamiyaCardColor.host : color }
}

struct MuteMark: View {
    let groupId: String
    /// The name's text style, where the bell follows the name. nil: as tall as the host mark.
    var style: BenahTextStyle? = nil
    let color: Color

    /// Optional: a card drawn without a signed-in account simply has no mark.
    @Environment(AppSession.self) private var session: AppSession?

    var body: some View {
        if session?.currentUser?.hasMuted(groupId) == true { MuteMarkIcon(style: style, color: color) }
    }
}

/// The bell itself, for a view that already knows the group is muted.
struct MuteMarkIcon: View {
    /// nil: as tall as the host mark.
    var style: BenahTextStyle? = nil
    let color: Color

    var body: some View {
        Image(systemName: "bell.slash")
            .font(markFont)
            .imageScale(.medium)
            .foregroundStyle(color)
            .accessibilityLabel("Muted")
    }

    private var markFont: Font {
        // The host mark doesn't grow with the text size setting, so the bell next to it doesn't either.
        guard let style else { return .system(size: 17, weight: .semibold) }
        return .custom(style.fontName, size: style.size * 0.75, relativeTo: style.relativeTo).weight(.semibold)
    }

    /// Inside a name on two lines, as tall as the smaller `HostMark.text`. The space doesn't break,
    /// so it stays with the last word.
    static func text(color: Color) -> Text {
        Text("\u{00A0}") + Text(Image(systemName: "bell.slash"))
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .accessibilityLabel(Text("Muted"))
    }
}
