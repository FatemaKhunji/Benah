// LoadState.swift
// The four states almost every screen goes through when it loads data.
//
// 📘 Learning note: MVVM in this project
//   • Model      = plain data (Models/), e.g. `Jamiya`
//   • View       = SwiftUI screen (Views/), only draws and forwards taps
//   • ViewModel  = (ViewModels/) an @Observable class that loads data, holds the
//                  screen's state and does the work when a button is tapped
//
// A view model usually exposes `var state: LoadState<[Jamiya]>` and the view shows it
// with `LoadStateView(state) { jamiyas in … }`, which draws the right thing for each case.

import Foundation

enum LoadState<Value> {
    /// Waiting for the first answer: show the skeleton.
    case loading
    /// Loaded, with something to show.
    case loaded(Value)
    /// Loaded, but there is nothing (new account): show the empty state.
    case empty
    /// Something went wrong: show the error with "Try again".
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

extension LoadState where Value: Collection {
    /// `.loaded` when the collection has items, otherwise `.empty`.
    static func from(_ items: Value) -> LoadState {
        items.isEmpty ? .empty : .loaded(items)
    }
}
