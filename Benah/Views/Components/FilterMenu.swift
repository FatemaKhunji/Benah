// FilterMenu.swift
// The filter button of Home's "See all" pages. It looks and works like the ones in the
// Jam'iya and Qattah tabs: a menu with a tick at the choice, one choice at a time.

import SwiftUI

/// The choices of one filter. The raw value is the text in the menu.
protocol FilterChoice: RawRepresentable, CaseIterable, Identifiable, Hashable where RawValue == String, AllCases: RandomAccessCollection {
    static var all: Self { get }
}

struct FilterMenu<Choice: FilterChoice>: View {
    @Binding var selection: Choice

    var body: some View {
        Menu {
            Picker("Show", selection: $selection) {
                ForEach(Choice.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            BenahIconView(.sliders, size: 18)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 36, height: 36)
                // Tinted, with a dot, only while something is filtered out.
                .background(selection == .all ? Color.clear : Color.benah.brandNavyTint, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if selection != .all {
                        Circle().fill(Color.benah.brandNavy)
                            .frame(width: 10, height: 10)
                            .padding(2)
                            .background(Color.benah.bgCanvas, in: Circle())
                            .offset(x: 2, y: -2)
                    }
                }
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Filter")
        .accessibilityValue(selection.rawValue)
    }
}
