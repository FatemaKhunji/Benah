// RadioMark.swift
// Sarah Aljannusani (28 Dec): the circle in front of a choice, so a list of choices never
// looks like plain text. Empty when not chosen, filled when chosen. Used in Report a
// problem and on the admin screens.

import SwiftUI

struct RadioMark: View {
    let isOn: Bool
    var color = Color.benah.brandNavy

    var body: some View {
        Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
            .font(.title3)
            .foregroundStyle(isOn ? color : Color.benah.textTertiary)
            .accessibilityHidden(true)
    }
}
