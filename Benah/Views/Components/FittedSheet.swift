// FittedSheet.swift
// A sheet as tall as what's in it, so a short one has no empty space in the middle.
// It grows when more loads (e.g. a screenshot) or the text is larger. When it reaches the top
// of the screen, the content scrolls.
//
// Use both: `.fittedSheet()` on the sheet's NavigationStack (or on the whole sheet), and
// `.setsSheetHeight()` on the ScrollView inside. Not for sheets with a keyboard or a long list.

import SwiftUI

private extension EnvironmentValues {
    /// The height the sheet's ScrollView needs, with the title and the buttons.
    @Entry var fittedSheetHeight: Binding<CGFloat>? = nil
}

private struct FittedSheet: ViewModifier {
    let isOn: Bool
    @State private var needed: CGFloat = 460
    /// The space for the home indicator. The system adds it to a sheet's height by itself.
    @State private var homeIndicator: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.fittedSheetHeight, isOn ? $needed : nil)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { homeIndicator = $0 }
            .presentationDetents(isOn ? [.height(max(needed - homeIndicator, 200))] : [.large])
            .presentationDragIndicator(.visible)
    }
}

private struct SetsSheetHeight: ViewModifier {
    let isOn: Bool
    @Environment(\.fittedSheetHeight) private var height

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) {
                ($0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom).rounded(.up)
            } action: { _, new in
                if isOn, new > 0 { height?.wrappedValue = new }
            }
    }
}

extension View {
    /// `isOn: false` keeps the full height.
    func fittedSheet(isOn: Bool = true) -> some View { modifier(FittedSheet(isOn: isOn)) }
    /// `isOn: false` for a page pushed inside the sheet: it scrolls in the height the first page set.
    func setsSheetHeight(isOn: Bool = true) -> some View { modifier(SetsSheetHeight(isOn: isOn)) }
}
