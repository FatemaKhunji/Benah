// TabBarVisibility.swift
// Lets a pushed screen hide the floating Benah tab bar (e.g. a screen that has
// its own button pinned to the bottom, like "Confirm my turn").
//
// 📘 Learning note
// MainTabView puts one `TabBarVisibility` in the environment. A screen adds
// `.hidesBenahTabBar()`: when it appears it adds 1 to `hidingScreens`, when it
// disappears it removes 1. We count instead of using true/false because when you
// push screen B on top of screen A, B can appear before A disappears.

import SwiftUI
import Observation

@Observable
@MainActor
final class TabBarVisibility {
    var hidingScreens = 0
    var isHidden: Bool { hidingScreens > 0 }
}

private struct HidesBenahTabBar: ViewModifier {
    @Environment(TabBarVisibility.self) private var tabBar: TabBarVisibility?

    func body(content: Content) -> some View {
        content
            .onAppear { tabBar?.hidingScreens += 1 }
            .onDisappear { tabBar?.hidingScreens = max(0, (tabBar?.hidingScreens ?? 1) - 1) }
    }
}

extension View {
    /// Hide the floating tab bar while this screen is on screen.
    func hidesBenahTabBar() -> some View { modifier(HidesBenahTabBar()) }
}
