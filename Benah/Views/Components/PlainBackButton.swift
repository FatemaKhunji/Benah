// PlainBackButton.swift
// Back only goes back. Without this, holding the Back button a little too long opens the iPhone's
// list of earlier pages: a bubble over the title, and an empty one when the page before is a tab
// (the tabs draw their own title, so the system has no name to show).
// Every page has it through `.benahScreenBackground()`.
//
// 📘 Learning note: why UIKit
// SwiftUI can only hide the system's Back button, and that also turns off the slide from the edge.
// In UIKit a page chooses the Back button shown on the page AFTER it (`backBarButtonItem`), so we
// give each page one that never accepts a menu. Its look and the slide stay the system's own.

import SwiftUI
import UIKit

struct PlainBackButton: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) {}

    final class Finder: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            var page: UIViewController = self
            while let parent = page.parent, !(parent is UINavigationController) { page = parent }
            guard let stack = page.parent as? UINavigationController else { return }
            // Every page so far: this one for the next page, the ones before it for this page.
            for other in stack.viewControllers where !(other.navigationItem.backBarButtonItem is NoMenuItem) {
                let item = NoMenuItem(title: "", style: .plain, target: nil, action: nil)
                item.accessibilityLabel = "Back"
                other.navigationItem.backBarButtonItem = item
            }
        }
    }

    /// The system fills in `menu` by itself; this one leaves it empty.
    private final class NoMenuItem: UIBarButtonItem {
        override var menu: UIMenu? {
            get { nil }
            set {}
        }
    }
}
