// Connectivity.swift
// Knows whether the phone is online, so screens can say "You're offline" and turn off
// actions (Pay, Accept, Swap) that can't really happen until the connection is back.
//
// 📘 Learning note: NWPathMonitor
// Apple's Network framework tells us every time the connection changes (Wi-Fi, mobile
// data, none). We keep one monitor for the whole app and publish `isOnline`.

import Foundation
import Network
import SwiftUI

@Observable
@MainActor
final class Connectivity {
    static let shared = Connectivity()
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        // The handler runs on a background queue, so it must NOT be main-actor code
        // (Swift would stop the app). It only passes the answer to the main actor.
        monitor.pathUpdateHandler = Self.makeHandler()
        monitor.start(queue: DispatchQueue(label: "benah.connectivity"))
    }

    nonisolated private static func makeHandler() -> @Sendable (NWPath) -> Void {
        { path in
            let online = path.status == .satisfied
            Task { @MainActor in Connectivity.shared.isOnline = online }
        }
    }
}

/// The thin bar shown at the top of every screen while offline.
struct OfflineBar: View {
    var body: some View {
        HStack(spacing: Space.s8) {
            Image(systemName: "wifi.slash").font(.footnote.weight(.semibold))
            Text("You're offline").benahFont(.captionStrong)
        }
        .foregroundStyle(Color.benah.textOnBrand)
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s8)
        .background(Color.benah.bgInverse, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Turns a button off while offline (Pay, Accept, Swap…).
    @MainActor func needsConnection() -> some View {
        disabled(!Connectivity.shared.isOnline)
    }
}
