// AnalyticsService.swift
// Records what people do in the app (screens opened, groups created…) with
// Firebase Analytics, which is free on the Spark plan.
//
// 📘 Learning note
// Analytics data shows up in the Firebase console → Analytics, usually a few hours
// later. To watch events live while testing, use Analytics → DebugView (see
// docs/GETTING_STARTED.md). Never put personal data (names, phone numbers) in events.
//
// Usage from a view model:   session.analytics.log(.groupCreated, ["module": "jamiya"])
// Usage on a screen:         .trackScreen("Home")

import SwiftUI
import FirebaseAnalytics

/// Event names in one place, so everyone on the team logs the same names.
enum AnalyticsEvent: String {
    case signUp = "sign_up"
    case login = "login"
    case groupCreated = "group_created"
    case groupJoined = "group_joined"
    case paymentCompleted = "payment_completed"
    case receiptScanned = "receipt_scanned"
    case reportSent = "report_sent"
}

protocol AnalyticsService: AnyObject, Sendable {
    func log(_ event: AnalyticsEvent, _ parameters: [String: String])
    func screen(_ name: String)
}

extension AnalyticsService {
    func log(_ event: AnalyticsEvent) { log(event, [:]) }
}

final class FirebaseAnalyticsService: AnalyticsService, @unchecked Sendable {
    func log(_ event: AnalyticsEvent, _ parameters: [String: String]) {
        Analytics.logEvent(event.rawValue, parameters: parameters)
    }

    func screen(_ name: String) {
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [AnalyticsParameterScreenName: name])
    }
}

/// The default when no analytics service is passed in: just prints, so you can see it in Xcode's console.
final class ConsoleAnalyticsService: AnalyticsService, @unchecked Sendable {
    func log(_ event: AnalyticsEvent, _ parameters: [String: String]) {
        #if DEBUG
        print("📊 \(event.rawValue) \(parameters)")
        #endif
    }

    func screen(_ name: String) {
        #if DEBUG
        print("📊 screen_view \(name)")
        #endif
    }
}

private struct TrackScreenModifier: ViewModifier {
    let name: String
    @Environment(AppSession.self) private var session

    func body(content: Content) -> some View {
        content.onAppear { session.analytics.screen(name) }
    }
}

extension View {
    /// Logs a screen view when this screen appears.
    func trackScreen(_ name: String) -> some View {
        modifier(TrackScreenModifier(name: name))
    }
}
