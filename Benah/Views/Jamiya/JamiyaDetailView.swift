// JamiyaDetailView.swift
// Opens one Jam'iya and shows the right screen for its stage:
//   waiting   → WaitingRoomView   (J3 host waiting room, J6 member view)
//   active    → ActiveJamiyaView  (J7)
//   completed → CompletedJamiyaView (J6)
// It listens live, so when the host starts the Jam'iya everyone's screen switches by itself.

import SwiftUI

struct JamiyaDetailView: View {
    let jamiyaId: String

    @Environment(AppSession.self) private var session
    @State private var jamiya: Jamiya?
    @State private var isGone = false
    /// The live connection failed: what's shown may be out of date until it reconnects.
    @State private var isStale = false

    var body: some View {
        Group {
            if let jamiya {
                switch jamiya.status {
                case .waiting: WaitingRoomView(jamiya: jamiya)
                case .active: ActiveJamiyaView(jamiya: jamiya)
                case .completed: CompletedJamiyaView(jamiya: jamiya)
                }
            } else if isGone {
                ContentUnavailableView("This Jam'iya isn't available",
                                       systemImage: "person.2.slash",
                                       description: Text("You left it, the host removed you, or it was cancelled."))
            } else {
                DetailSkeleton()
            }
        }
        // An administrator is looking at this group (task X2).
        .safeAreaInset(edge: .top, spacing: 0) { GroupReviewBanner(groupId: jamiyaId) }
        // Says so when what's shown may be out of date (no connection, or the live link broke).
        .safeAreaInset(edge: .top, spacing: 0) {
            if jamiya != nil && (isStale || !Connectivity.shared.isOnline) {
                HStack(spacing: Space.s8) {
                    ProgressView().controlSize(.mini)
                    Text("Not up to date · reconnecting…").benahFont(.caption)
                }
                .foregroundStyle(Color.benah.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.s4)
                .background(Color.benah.bgCanvas)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        // Solid bar so cards don't scroll under the back and ⋯ buttons.
        .toolbarBackground(Color.benah.bgCanvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(HidesTabBarUntilLeaving())
        .task { await listen() }
    }

    private func listen() async {
        guard let me = session.currentUser else { return }
        let service = JamiyaService(store: session.store, me: me)
        // If the live link breaks, keep showing the last data (marked out of date) and
        // try again every few seconds until this screen closes.
        while !Task.isCancelled {
            do {
                for try await latest in service.watch(jamiyaId) {
                    jamiya = latest
                    isStale = false
                    isGone = latest == nil
                    if let latest {
                        await MemberNames.shared.load(latest.memberIds, from: session.store)
                        if latest.isDueToStart { await service.autoStartIfDue(latest.id) }
                        await service.moveOnIfDue(latest)
                    }
                }
                return
            } catch {
                if Task.isCancelled { return }
                if jamiya == nil { isGone = true; return }
                isStale = true
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// Hides the floating tab bar like `.hidesBenahTabBar()`, but gives it back as soon as going back
/// is certain, so it returns together with the page behind. (`.onDisappear` alone runs only once
/// the page has finished sliding away, so the bar came in late.)
private struct HidesTabBarUntilLeaving: ViewModifier {
    @Environment(TabBarVisibility.self) private var tabBar: TabBarVisibility?
    /// This screen's own 1 in `hidingScreens`: added once, taken back once.
    @State private var isHiding = false

    func body(content: Content) -> some View {
        content
            .background(LeavingWatcher { isLeaving in
                if isLeaving {
                    withAnimation(.easeOut(duration: 0.25)) { show() }
                } else {
                    hide()
                }
            })
            .onAppear { hide() }
            .onDisappear { show() }
    }

    private func hide() {
        guard !isHiding else { return }
        isHiding = true
        tabBar?.hidingScreens += 1
    }

    private func show() {
        guard isHiding else { return }
        isHiding = false
        if let tabBar { tabBar.hidingScreens = max(0, tabBar.hidingScreens - 1) }
    }
}

/// Says when the page it's in is going back: right away for the back arrow, and for a slide from
/// the edge once the finger lets go far enough. A slide that is let go too early says nothing.
///
/// 📘 Learning note: SwiftUI doesn't tell us about a slide in progress, but UIKit does. An
/// invisible view controller inside the page hears `viewWillDisappear` and asks the transition.
private struct LeavingWatcher: UIViewControllerRepresentable {
    let onChange: (Bool) -> Void

    func makeUIViewController(context: Context) -> Watcher { Watcher() }
    func updateUIViewController(_ watcher: Watcher, context: Context) { watcher.onChange = onChange }

    final class Watcher: UIViewController {
        var onChange: ((Bool) -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // Not when another page opens on top of this one.
            guard isGoingBack, let transition = navigation?.transitionCoordinator ?? transitionCoordinator else { return }
            if transition.isInteractive {
                transition.notifyWhenInteractionChanges { [weak self] context in
                    if !context.isCancelled { self?.onChange?(true) }
                }
            } else {
                // After this update, so the page behind has already asked to hide the bar if it does.
                DispatchQueue.main.async { [weak self] in self?.onChange?(true) }
            }
            // Caught and dragged back while it was still moving: this page stays after all.
            transition.animate(alongsideTransition: nil) { [weak self] context in
                if context.isCancelled { self?.onChange?(false) }
            }
        }

        /// Remembered while on screen: on the way out, the page may already have left its parents.
        private weak var navigation: UINavigationController?
        private weak var page: UIViewController?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            var top: UIViewController = self
            while let parent = top.parent, !(parent is UINavigationController) { top = parent }
            page = top
            navigation = top.parent as? UINavigationController
        }

        private var isGoingBack: Bool {
            guard let page, let navigation else { return false }
            return !navigation.viewControllers.contains(page)
        }
    }
}

/// Grey placeholder shapes while a Jam'iya loads (instead of a spinner).
private struct DetailSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            SkeletonBlock(width: 180, height: 26)
            SkeletonBlock(height: 120, cornerRadius: Radius.lg)
            SkeletonBlock(width: 120, height: 18)
            SkeletonBlock(height: 200, cornerRadius: Radius.lg)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s16)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
