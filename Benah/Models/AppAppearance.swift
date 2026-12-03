// AppAppearance.swift
// Light / Dark / System, chosen in Profile → Preferences.
// Saved on this phone only (with @AppStorage), not in Firestore: it's a device setting.
//
//   @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "benah.appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// nil = follow the iPhone's setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
