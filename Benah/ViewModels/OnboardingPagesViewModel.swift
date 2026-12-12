// OnboardingPagesViewModel.swift
// Task A1 (Splash & onboarding), owner: Sarah.
//
// Holds the three onboarding pages (Figma "00 · Launch & onboarding":
// Onboarding-Jamiya, Onboarding-Lammah, Onboarding-Qattah) and which one is showing.
//
// 📘 Learning note: why a view model here?
// The view only draws. Everything that "decides" (which page comes next, when
// onboarding is finished) lives here, so it can be tested without a screen.

import Foundation
import Observation

/// One onboarding page: a feature, its headline and a short explanation.
struct OnboardingPage: Identifiable, Equatable {
    let module: Module
    let title: String
    let message: String

    var id: Module { module }
}

@Observable
@MainActor
final class OnboardingPagesViewModel {
    /// Copy word for word from Figma (00 · Launch & onboarding).
    let pages: [OnboardingPage] = [
        OnboardingPage(module: .jamiya,
                       title: "Save together in a Jam'iya",
                       message: "Join a trusted circle, pay in each month and choose when you'd like your payout."),
        OnboardingPage(module: .lammah,
                       title: "Plan Lammahs with ease",
                       message: "Find a date that works for everyone, vote on the place and share the costs fairly."),
        OnboardingPage(module: .qattah,
                       title: "Split bills without the awkwardness",
                       message: "Scan a receipt, pick what you had and collect money in a few taps."),
    ]

    /// The page on screen. The pager (swipe) and the Next button both change it.
    var currentModule: Module = .jamiya

    private let onFinish: () -> Void

    /// - Parameter onFinish: called by Skip and Get started. OnboardingView then shows
    ///   the welcome cards with Create account / I already have an account.
    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    var currentIndex: Int {
        pages.firstIndex { $0.module == currentModule } ?? 0
    }

    var isLastPage: Bool { currentIndex == pages.count - 1 }

    /// "Next" on the first pages, "Get started" on the last one (as in Figma).
    var primaryButtonTitle: String { isLastPage ? "Get started" : "Next" }

    func primaryButtonTapped() {
        if isLastPage {
            finish()
        } else {
            currentModule = pages[currentIndex + 1].module
        }
    }

    func skip() { finish() }

    private func finish() { onFinish() }
}
