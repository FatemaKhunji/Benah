// JamiyaWallet.swift
// Opens and closes a Jam'iya from the card stack the way Apple Wallet does: the tapped card
// glides to the top and becomes the page, while the other cards drop away and fade.
//
// 📘 Learning note: how it works
// The page is pushed at once, without the usual slide. On top of everything we draw a copy of the
// Jam'iya tab (JamiyaWalletOverlay) that looks exactly like the real one, and animate that copy
// until only the page is left. Closing plays it backwards and then removes the page. The real
// tab never changes, so sliding back from the edge is the normal slide with everything in place.

import SwiftUI

@Observable @MainActor
final class JamiyaWallet {
    enum Phase { case idle, opening, open, closing }

    struct Card: Identifiable {
        var jamiya: Jamiya
        let depth: Int
        /// Where it was when tapped, and where it lies when nobody is pulling.
        let start: CGRect
        let rest: CGRect
        var id: String { jamiya.id }
    }

    /// The copy of the tab: back card first.
    struct Scene {
        var cards: [Card]
        let myId: String
        let swaps: [String: [SwapRequest]]
        let header: AnyView
        let headerFrame: CGRect
        let banners: AnyView
        let bannersFrame: CGRect
        /// The cards are on a page of their own, not on the tab: its bar ends at `headerFrame` and stays
        /// as it is, and there is no tab bar.
        let isPage: Bool
        /// The Completed row under the stack.
        let footer: AnyView?
        let footerFrame: CGRect
    }

    private(set) var phase = Phase.idle
    private(set) var openId: String?
    private(set) var scene: Scene?
    /// 0: the stack. 1: the page.
    private(set) var progress: CGFloat = 0
    /// Where the page's own top card is. Nil when the page has none: then everything just fades.
    private(set) var pageCard: CGRect?
    private(set) var onlyFades = false

    var isMoving: Bool { phase == .opening || phase == .closing }
    func isMoving(_ id: String) -> Bool { isMoving && openId == id }

    // Measured while the tab is on screen; nothing redraws when they change.
    @ObservationIgnored private var frames: [String: CGRect] = [:]
    @ObservationIgnored private var headerFrame = CGRect.zero
    @ObservationIgnored private var bannersFrame = CGRect.zero
    @ObservationIgnored private var footerFrame = CGRect.zero

    func note(_ id: String, _ frame: CGRect) { if phase == .idle { frames[id] = frame } }
    func noteHeader(_ frame: CGRect) { if phase == .idle { headerFrame = frame } }
    func noteBanners(_ frame: CGRect) { if phase == .idle { bannersFrame = frame } }
    func noteFooter(_ frame: CGRect) { if phase == .idle { footerFrame = frame } }
    func notePageCard(_ id: String, _ frame: CGRect) { if openId == id, pageCard != frame { pageCard = frame } }

    private static let spring = Animation.spring(duration: 0.42, bounce: 0.06)
    private static let fade = Animation.easeInOut(duration: 0.25)

    /// Something changed on the open page: its card folds back with that, not with what it said when tapped.
    func update(_ jamiya: Jamiya) {
        guard phase != .idle, let place = scene?.cards.firstIndex(where: { $0.id == jamiya.id }),
              scene?.cards[place].jamiya != jamiya else { return }
        scene?.cards[place].jamiya = jamiya
    }

    /// `push` shows the page. A second tap while a card is moving does nothing.
    /// `barBottom`: the cards are on a page, under its bar.
    func open(_ jamiya: Jamiya, in items: [Jamiya], myId: String, swaps: [String: [SwapRequest]] = [:], pull: JamiyaStackPull, reduceMotion: Bool,
              header: AnyView = AnyView(EmptyView()), banners: AnyView = AnyView(EmptyView()), footer: AnyView? = nil,
              barBottom: CGFloat? = nil, push: @escaping () -> Void) {
        guard phase == .idle else { return }
        let cards = items.enumerated().reversed().compactMap { depth, item -> Card? in
            guard let frame = frames[item.id] else { return nil }
            let moved = pull.distance + pull.spread(place: items.count - 1 - depth, count: items.count)
            return Card(jamiya: item, depth: depth, start: frame, rest: frame.offsetBy(dx: 0, dy: -moved))
        }
        guard cards.contains(where: { $0.id == jamiya.id }) else { return push() }
        scene = Scene(cards: cards, myId: myId, swaps: swaps, header: header,
                      headerFrame: barBottom.map { CGRect(x: 0, y: 0, width: 0, height: $0) } ?? headerFrame,
                      banners: banners, bannersFrame: bannersFrame, isPage: barBottom != nil, footer: footer, footerFrame: footerFrame)
        openId = jamiya.id
        pageCard = nil
        progress = 0
        onlyFades = reduceMotion
        phase = .opening
        Self.withoutAnimation(push)
        Task {
            // The page has to be laid out before the card knows where to land.
            for _ in 0..<25 where pageCard == nil && !onlyFades { try? await Task.sleep(for: .milliseconds(16)) }
            try? await Task.sleep(for: .milliseconds(30))
            guard phase == .opening, openId == jamiya.id else { return }
            if pageCard == nil { onlyFades = true }
            withAnimation(onlyFades ? Self.fade : Self.spring) { progress = 1 } completion: { [self] in
                if phase == .opening { phase = .open }
            }
        }
    }

    /// The Back button: everything in reverse, then `pop` removes the page.
    func close(pop: @escaping () -> Void) {
        // Pressed before the card has landed (VoiceOver can): leave at once instead of doing nothing.
        if phase == .opening {
            reset()
            return pop()
        }
        guard phase == .open else { return }
        phase = .closing
        Task {
            // The copy has to be on screen, still showing the page, before it can move.
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(onlyFades ? Self.fade : Self.spring) { progress = 0 } completion: { [self] in
                guard phase == .closing else { return }
                Self.withoutAnimation(pop)
                Task {
                    // The copy stays until the real tab is back underneath.
                    try? await Task.sleep(for: .milliseconds(150))
                    if phase == .closing { reset() }
                }
            }
        }
    }

    /// The page on top of the tab changed without the Back button.
    func pageChanged(to id: String?) {
        guard phase != .idle, id != openId, !(phase == .closing && id == nil) else { return }
        reset()
    }

    private func reset() {
        phase = .idle
        openId = nil
        scene = nil
        pageCard = nil
        progress = 0
    }

    /// The navigation stack slides pages in and out through UIKit, a moment after the change, and
    /// doesn't listen to SwiftUI's `disablesAnimations`. So UIKit's animations rest for that moment.
    private static func withoutAnimation(_ change: () -> Void) {
        UIView.setAnimationsEnabled(false)
        change()
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            UIView.setAnimationsEnabled(true)
        }
    }
}

// MARK: - The moving copy of the tab

/// Above the whole Jam'iya tab, and only while a card is moving.
struct JamiyaWalletOverlay: View {
    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?

    var body: some View {
        if let wallet, wallet.isMoving, let scene = wallet.scene {
            let progress = wallet.progress
            ZStack(alignment: .bottom) {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        Color.benah.bgCanvas.opacity(1 - progress)
                            .padding(.top, scene.isPage ? scene.headerFrame.maxY : 0)
                        placed(scene.banners, scene.bannersFrame).modifier(Leaves(progress: progress, blurs: !wallet.onlyFades))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .mask { BelowHeader(edge: scene.headerFrame.maxY) } // scrolled up, it stays under the title
                        if let footer = scene.footer {
                            placed(footer, scene.footerFrame).modifier(Leaves(progress: progress, blurs: !wallet.onlyFades))
                                .offset(y: wallet.onlyFades ? 0 : progress * geo.size.height * 0.75)
                        }
                        cards(wallet, scene, screen: geo.size.height)
                        placed(scene.header, scene.headerFrame).blur(radius: wallet.onlyFades ? 0 : progress * 8)
                            .modifier(FadesBetween(progress: progress, from: 0, to: wallet.onlyFades ? 1 : Self.headerGone))
                    }
                }
                .ignoresSafeArea()
                if !scene.isPage {
                    BenahTabBar(selection: .constant(.jamiya))
                        .padding(.bottom, Space.s4)
                        .offset(y: wallet.onlyFades ? 0 : progress * 60)
                        .opacity(1 - progress)
                }
            }
            .contentShape(Rectangle())
            .accessibilityHidden(true)
        }
    }

    private func placed(_ view: AnyView, _ frame: CGRect) -> some View {
        view.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    /// The tapped card keeps its place between the cards behind it and those in front of it.
    @ViewBuilder private func cards(_ wallet: JamiyaWallet, _ scene: JamiyaWallet.Scene, screen: CGFloat) -> some View {
        let place = wallet.onlyFades ? nil : scene.cards.firstIndex { $0.id == wallet.openId }
        dropping(Array(scene.cards[..<(place ?? scene.cards.count)]), wallet, scene, screen: screen)
        if let place {
            opening(scene.cards[place], wallet, scene)
            dropping(Array(scene.cards[(place + 1)...]), wallet, scene, screen: screen)
        }
    }

    private func start(_ card: JamiyaWallet.Card, _ wallet: JamiyaWallet) -> CGRect {
        wallet.phase == .closing ? card.rest : card.start
    }

    /// The other cards drop off the bottom. They blur and fade as one picture: faded one by one,
    /// the texts of the cards underneath would show through.
    private func dropping(_ cards: [JamiyaWallet.Card], _ wallet: JamiyaWallet, _ scene: JamiyaWallet.Scene, screen: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(cards) { card in
                let from = start(card, wallet)
                JamiyaStackCard(jamiya: card.jamiya, isFront: card.depth == 0, myId: scene.myId,
                                swaps: scene.swaps[card.id] ?? [],
                                isTight: scene.isPage && JamiyaCardStack.isTight(card.depth, of: scene.cards.count))
                    .frame(width: from.width, height: from.height)
                    .background { JamiyaCardBack(depth: card.depth) }
                    .offset(x: from.minX, y: from.minY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .compositingGroup()
        .blur(radius: wallet.onlyFades ? 0 : wallet.progress * 14)
        // Solid until they have left the opened card, so nothing mixes with it.
        .modifier(FadesBetween(progress: wallet.progress, from: wallet.onlyFades ? 0 : 0.2, to: wallet.onlyFades ? 1 : 0.9))
        .offset(y: wallet.onlyFades ? 0 : wallet.progress * screen * 0.75)
        .mask { BelowHeader(edge: scene.headerFrame.maxY) }
    }

    /// The opened card lands on the page's card and turns into it.
    private func opening(_ card: JamiyaWallet.Card, _ wallet: JamiyaWallet, _ scene: JamiyaWallet.Scene) -> some View {
        let from = start(card, wallet), progress = wallet.progress
        let end = wallet.pageCard?.minY ?? from.minY
        // Until it's finished a Jam'iya has the same amount on both, so they blend. After that the
        // first text goes before the next one comes.
        let blends = card.jamiya.status != .completed
        return ZStack {
            JamiyaStackCard(jamiya: card.jamiya, isFront: card.depth == 0, myId: scene.myId,
                                swaps: scene.swaps[card.id] ?? [],
                                isTight: scene.isPage && JamiyaCardStack.isTight(card.depth, of: scene.cards.count))
                .modifier(FadesBetween(progress: progress, from: 0, to: blends ? 1 : 0.45))
            JamiyaPageCard(jamiya: card.jamiya, myId: scene.myId)
                .modifier(FadesBetween(progress: progress, from: blends ? 0 : 0.45, to: blends ? 1 : 0.9, comesIn: true))
        }
        .frame(width: from.width, height: from.height)
        .background { JamiyaCardBack(depth: card.depth, opened: progress) }
        .geometryGroup() // or the round's text goes its own way instead of moving with the card
        .offset(x: from.minX, y: from.minY + (end - from.minY) * progress)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The title makes room first, then the card moves up into its place.
        .mask { BelowHeader(edge: wallet.onlyFades ? 0 : scene.headerFrame.maxY * (1 - progress / Self.headerGone)) }
    }

    /// The title is gone after this part of the movement (and only comes back in it on the way back).
    private static let headerGone: CGFloat = 0.4

    /// Like on the tab itself: a card that was scrolled up stays under the title.
    private struct BelowHeader: View, Animatable {
        var edge: CGFloat
        var animatableData: CGFloat {
            get { edge }
            set { edge = newValue }
        }
        var body: some View {
            VStack(spacing: 0) {
                // With the space under the title (see fixedTabHeader).
                Color.clear.frame(height: max(0, edge) + min(max(0, edge), Space.s4))
                Color.black
            }
        }
    }

    /// Fades during one part of the movement. `Animatable`, or SwiftUI would only know the start and the end.
    private struct FadesBetween: ViewModifier, Animatable {
        var progress: CGFloat
        let from: CGFloat
        let to: CGFloat
        var comesIn = false
        var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }
        func body(content: Content) -> some View {
            let part = min(max((progress - from) / (to - from), 0), 1)
            content.opacity(comesIn ? part : 1 - part)
        }
    }

    private struct Leaves: ViewModifier {
        let progress: CGFloat
        let blurs: Bool
        func body(content: Content) -> some View {
            content.blur(radius: blurs ? progress * 8 : 0).opacity(1 - progress)
        }
    }
}

// MARK: - The page

private struct WalletPageCard: ViewModifier {
    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?
    let id: String

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { wallet?.notePageCard(id, $0) }
            // The moving card is drawn instead.
            .opacity(wallet?.isMoving(id) == true && wallet?.onlyFades == false ? 0 : 1)
    }
}

private struct WalletPageDetails: ViewModifier {
    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?
    let id: String

    func body(content: Content) -> some View {
        let hidden = wallet.map { $0.isMoving(id) && !$0.onlyFades ? 1 - $0.progress : 0 } ?? 0
        content.blur(radius: hidden * 12).opacity(1 - hidden)
    }
}

extension View {
    /// The page's top card, where the tapped card lands.
    func walletPageCard(_ id: String) -> some View { modifier(WalletPageCard(id: id)) }
    /// What's below that card: comes into focus as the card lands.
    func walletPageDetails(_ id: String) -> some View { modifier(WalletPageDetails(id: id)) }
    /// Back folds the page into the stack again, if it was opened from there.
    func walletBackButton(_ id: String, pop: @escaping () -> Void) -> some View { modifier(WalletBackButton(id: id, pop: pop)) }
}

private struct WalletBackButton: ViewModifier {
    @Environment(JamiyaWallet.self) private var wallet: JamiyaWallet?
    let id: String
    let pop: () -> Void

    func body(content: Content) -> some View {
        content.background {
            if let wallet, wallet.openId == id {
                BackAction { wallet.close(pop: pop) }.accessibilityHidden(true)
            }
        }
    }
}

/// Gives the system's own Back button another action. Its look and the slide from the edge stay.
///
/// 📘 Learning note: SwiftUI has no way to do this without hiding the button (which also turns the
/// slide off), but UIKit does: `backAction` on the page's navigation item.
private struct BackAction: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) { finder.action = action }
    static func dismantleUIViewController(_ finder: Finder, coordinator: ()) { finder.page?.navigationItem.backAction = nil }

    final class Finder: UIViewController {
        var action: () -> Void = {}
        weak var page: UIViewController?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            var top: UIViewController = self
            while let parent = top.parent, !(parent is UINavigationController) { top = parent }
            guard top.parent is UINavigationController else { return }
            page = top
            top.navigationItem.backAction = UIAction { [weak self] _ in self?.action() }
        }
    }
}
