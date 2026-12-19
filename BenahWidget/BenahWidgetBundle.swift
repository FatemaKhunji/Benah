// BenahWidgetBundle.swift
// The widget extension's entry point. More Benah widgets (Overview, Needs you) get
// added to this list later.

import SwiftUI
import WidgetKit

@main
struct BenahWidgetBundle: WidgetBundle {
    var body: some Widget {
        UpNextWidget()
        BenahLiveActivity()
    }
}
