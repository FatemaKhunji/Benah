// BenahTabBar.swift
// The floating "glass" tab bar at the bottom of the main screens.
// Five tabs: Home, Jam'iya, Qattah, Lammah, Profile. One pill marks the active tab,
// in that module's own colour (navy for Home and Profile):
// a tap glides it over, and a finger sliding along the bar carries it with it. The page opens on release.
//
// 📘 Learning note
// We draw our own bar instead of using the system TabView bar because the design
// has a custom floating pill shape. MainTabView hides the system bar and shows this.

import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home, jamiya, qattah, lammah, profile
    var id: String { rawValue }
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .jamiya: "Jam'iya"
        case .lammah: "Lammah"
        case .qattah: "Qattah"
        case .profile: "Profile"
        }
    }

    var icon: BenahIcon {
        switch self {
        case .home: .home
        case .jamiya: .jamiya
        case .lammah: .lammah
        case .qattah: .qattah
        case .profile: .user
        }
    }

    /// nil for Home and Profile, which use the brand navy.
    private var module: Module? {
        switch self {
        case .home, .profile: nil
        case .jamiya: .jamiya
        case .lammah: .lammah
        case .qattah: .qattah
        }
    }

    /// The icon and text while this tab is active, and the pill behind them.
    var color: Color { module?.color ?? Color.benah.brandNavy }
    var tint: Color { module?.tint ?? Color.benah.brandNavyTint }
}

/// Where the pill is, shared by the bars of all five tabs, so it carries on moving when the page changes.
///
/// 📘 Learning note: every tab's page has its own copy of the bar. An ordinary `withAnimation` lives in
/// one copy only, so the next one would start at the end. Here the place is worked out from the time
/// (`Spring` is just maths), so all copies always agree.
@Observable @MainActor
final class TabBarMotion {
    /// A number on its way from one value to another.
    struct Track {
        private var from: Double
        private(set) var target: Double
        private var velocity = 0.0
        private var start = Date.distantPast
        private var spring = Spring(duration: 0.35, bounce: 0.15)

        init(_ value: Double) { from = value; target = value }

        func value(at now: Date) -> Double {
            let time = now.timeIntervalSince(start)
            guard time < 1 else { return target }
            return from + spring.value(target: target - from, initialVelocity: velocity, time: max(0, time))
        }

        mutating func go(to new: Double, spring: Spring, at now: Date = .now) {
            let time = now.timeIntervalSince(start)
            let speed = time < 1 ? self.spring.velocity(target: target - from, initialVelocity: velocity, time: max(0, time)) : 0
            (from, velocity) = (value(at: now), speed)
            (target, start, self.spring) = (new, now, spring)
        }
    }

    /// In tabs: 0 is the first, 1.5 halfway between the second and third.
    private(set) var place: Track
    /// 0 at rest, 1 under a finger: the bar and the pill grow a little.
    private(set) var lift = Track(0)
    private(set) var isPressed = false
    private(set) var isMoving = false
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private let haptic = UISelectionFeedbackGenerator()

    init(_ tab: AppTab = .home) { place = Track(Double(tab.index)) }

    /// The tab nearest to where the pill is going.
    var nearest: AppTab { AppTab.allCases[min(max(Int(place.target.rounded()), 0), AppTab.allCases.count - 1)] }

    func finger(at new: Double) {
        let new = min(max(new, 0), Double(AppTab.allCases.count - 1))
        let before = nearest
        place.go(to: new, spring: Spring(duration: 0.18, bounce: 0))
        if isPressed {
            if nearest != before { haptic.selectionChanged() }
        } else {
            isPressed = true
            haptic.prepare()
            lift.go(to: 1, spring: Spring(duration: 0.25, bounce: 0.2))
        }
        keepMoving()
    }

    func settle(on tab: AppTab) {
        guard isPressed || place.target != Double(tab.index) else { return }
        isPressed = false
        place.go(to: Double(tab.index), spring: Spring(duration: 0.35, bounce: 0.15))
        lift.go(to: 0, spring: Spring(duration: 0.35, bounce: 0.15))
        keepMoving()
    }

    /// Redraws every frame only while something moves.
    private func keepMoving() {
        isMoving = true
        rest?.cancel()
        rest = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { isMoving = false }
        }
    }
}

struct BenahTabBar: View {
    @Binding var selection: AppTab
    /// Tapping the tab you're already on (like Instagram or WhatsApp): its screen scrolls to the top.
    var onReselect: (AppTab) -> Void = { _ in }
    @Environment(TabBarMotion.self) private var motion: TabBarMotion?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var width: CGFloat = 0
    @GestureState private var isTouched = false

    private var isMirrored: Bool { layoutDirection == .rightToLeft }
    private var tabs: [AppTab] { isMirrored ? AppTab.allCases.reversed() : AppTab.allCases }
    private var slot: CGFloat { width / CGFloat(AppTab.allCases.count) }

    var body: some View {
        TimelineView(.animation(paused: motion?.isMoving != true || reduceMotion)) { context in
            let lift = reduceMotion ? 0 : motion?.lift.value(at: context.date) ?? 0
            bar(place: place(at: context.date), lift: lift)
                .scaleEffect(1 + 0.025 * lift)
        }
        .padding(.horizontal, Space.s16)
        // Left to right is worked out here, so the finger and the pill always mean the same side.
        .environment(\.layoutDirection, .leftToRight)
        // Taken over by the system (a call, the app switcher): back to the open tab.
        .onChange(of: isTouched) { _, touched in
            if !touched, motion?.isPressed == true { motion?.settle(on: selection) }
        }
    }

    private func place(at now: Date) -> Double {
        guard let motion else { return Double(selection.index) }
        return reduceMotion ? Double(motion.nearest.index) : motion.place.value(at: now)
    }

    /// The tab under the pill: the open one, or the nearest while a finger slides.
    private var active: AppTab { motion?.nearest ?? selection }

    private func bar(place: Double, lift: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in item(tab) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(alignment: .leading) {
            // Under a finger the pill turns to glass.
            // Its colour follows the tab it is nearest to, also while sliding.
            Capsule().fill(active.tint)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: active)
                .opacity(1 - 0.5 * lift)
                .background { if lift > 0.01 { Color.clear.glassEffect(.clear, in: .capsule).opacity(lift) } }
                .frame(width: slot, height: 52)
                .scaleEffect(1 + 0.1 * lift)
                .offset(x: slot * (isMirrored ? Double(AppTab.allCases.count - 1) - place : place))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background { Capsule().fill(Color.benah.bgGlass) }
        .glassEffect(.regular, in: .capsule)
        .overlay { Capsule().strokeBorder(Color.benah.borderDefault, lineWidth: 1) }
        .elevation(.raised)
        .contentShape(Capsule())
        // First in line: once the finger slides, letting go doesn't also press the tab it started on.
        .highPriorityGesture(slide)
    }

    private func item(_ tab: AppTab) -> some View {
        let isActive = tab == active
        return Button { choose(tab) } label: {
            VStack(spacing: 2) {
                BenahIconView(tab.icon, size: 22)
                Text(tab.title).benahFont(.labelS).lineLimit(1)
            }
            .foregroundStyle(isActive ? tab.color : Color.benah.textSecondary)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isActive)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == selection ? .isSelected : [])
        .accessibilitySortPriority(Double(-tab.index))
    }

    /// Only once the finger really moves. Taps belong to the buttons: with no minimum distance this
    /// took them too, and on a busy phone a very short tap was lost.
    private var slide: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($isTouched) { _, touched, _ in touched = true }
            .onChanged { touch in
                motion?.finger(at: place(under: touch.location.x))
            }
            .onEnded { touch in
                let place = Int(place(under: touch.location.x).rounded())
                choose(AppTab.allCases[min(max(place, 0), AppTab.allCases.count - 1)], isTap: false)
            }
    }

    private func place(under x: CGFloat) -> Double {
        guard slot > 0 else { return Double(selection.index) }
        let place = Double((x - 4) / slot) - 0.5
        return isMirrored ? Double(AppTab.allCases.count - 1) - place : place
    }

    private func choose(_ tab: AppTab, isTap: Bool = true) {
        motion?.settle(on: tab)
        if tab != selection { selection = tab } else if isTap { onReselect(tab) }
    }
}

extension EnvironmentValues {
    /// How many times this tab was tapped while it was already open.
    @Entry var tabReselects = 0
}

private struct ScrollsToTopOnReselect: ViewModifier {
    @Environment(\.tabReselects) private var reselects
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .top)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: reselects) {
                withAnimation(reduceMotion ? nil : .default) { position.scrollTo(edge: .top) }
            }
    }
}

extension View {
    /// A tab's title and round buttons: they stay still at the top, and the scroll view (or list)
    /// this is put on scrolls and bounces underneath.
    func fixedTabHeader(@ViewBuilder _ header: () -> some View) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            header()
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s16)
                .padding(.bottom, Space.s4)
                .frame(maxWidth: .infinity)
                // The page's own colour, fading out below: no line where the content goes under.
                .background { Color.benah.bgCanvas.ignoresSafeArea(edges: .top) }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [Color.benah.bgCanvas, Color.benah.bgCanvas.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: Space.s12)
                        .offset(y: Space.s12)
                        .allowsHitTesting(false)
                }
        }
    }

    /// Put on a tab's scroll view: tapping the open tab again goes back to the top.
    func scrollsToTopOnReselect() -> some View { modifier(ScrollsToTopOnReselect()) }
}

#Preview {
    struct PreviewHost: View {
        @State var tab: AppTab = .home
        @State var motion = TabBarMotion()
        var body: some View {
            ZStack(alignment: .bottom) {
                Color.benah.bgCanvas.ignoresSafeArea()
                BenahTabBar(selection: $tab)
            }
            .environment(motion)
        }
    }
    return PreviewHost()
}
