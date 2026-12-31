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
    @ObservationIgnored private var monitor = NWPathMonitor()
    /// Asks Benah's server while offline.
    @ObservationIgnored private var checking: Task<Void, Never>?
    /// The monitor's first answer after the server was reached can still be the old "offline": skip it.
    @ObservationIgnored private var skipsNextOffline = false

    private init() { listen() }

    private func listen() {
        // The handler runs on a background queue, so it must NOT be main-actor code
        // (Swift would stop the app). It only passes the answer to the main actor.
        monitor.pathUpdateHandler = Self.makeHandler(for: ObjectIdentifier(monitor))
        monitor.start(queue: DispatchQueue(label: "benah.connectivity"))
    }

    nonisolated private static func makeHandler(for id: ObjectIdentifier) -> @Sendable (NWPath) -> Void {
        { path in
            let online = path.status == .satisfied
            Task { @MainActor in Connectivity.shared.update(online, from: id) }
        }
    }

    private func update(_ online: Bool, from id: ObjectIdentifier) {
        guard id == ObjectIdentifier(monitor) else { return } // an old monitor
        let skips = skipsNextOffline
        skipsNextOffline = false
        if !online && skips { return }
        isOnline = online
        checking?.cancel()
        checking = online ? nil : Task { await checkUntilOnline() }
    }

    /// iOS doesn't always say that the connection is back (often in the simulator), and "You're offline"
    /// stayed until the app was opened again. So while offline, this asks every few seconds.
    private func checkUntilOnline() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            guard await Self.reachesServer(), !Task.isCancelled else { continue }
            isOnline = true
            // A new monitor, so the next time it goes offline is noticed too.
            monitor.cancel()
            monitor = NWPathMonitor()
            skipsNextOffline = true
            listen()
            return
        }
    }

    /// Any answer counts, whatever it says.
    nonisolated private static func reachesServer() async -> Bool {
        var request = URLRequest(url: URL(string: "https://firestore.googleapis.com/")!)
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = 5
        return (try? await URLSession.shared.data(for: request)) != nil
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
