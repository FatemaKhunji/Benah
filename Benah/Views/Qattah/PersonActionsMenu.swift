// PersonActionsMenu.swift
// The ••• behind a person's row in a Qattah: slide the row left to see it, tap it for what the
// host can do for them. Only the actions that are possible now are in it.
//
// 📘 Learning note: a native menu draws its icons in one colour. An image that carries its own
// colour (.alwaysOriginal) keeps it, so the bell can be teal and the banknote green.

import SwiftUI

struct PersonActionsMenu: View {
    let name: String
    /// Reminded less than an hour ago: "Reminded" in grey, and it does nothing.
    let isReminded: Bool
    /// nil = not possible for this person, so it isn't shown.
    var onRemind: (() -> Void)?
    var onMarkPaid: (() -> Void)?
    var onReportPaid: (() -> Void)?
    var onRemove: (() -> Void)?

    /// The circle you see, and the area you can tap.
    private let circle: CGFloat = 32
    static let tapSize: CGFloat = 44

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Menu {
            if let onRemind {
                Button(action: onRemind) {
                    label(isReminded ? "Reminded" : "Remind", symbol: "bell",
                          color: isReminded ? Color.benah.textTertiary : Color.benah.qattah)
                }
                .disabled(isReminded)
                .needsConnection()
            }
            if let onMarkPaid {
                Button(action: onMarkPaid) { label("Mark as paid", symbol: "banknote", color: Color.benah.success) }
                    .needsConnection()
            }
            if let onReportPaid {
                Button(action: onReportPaid) { label("Paid by mistake?", symbol: "flag", color: Color.benah.warning) }
                    .needsConnection()
            }
            if let onRemove {
                Button(role: .destructive, action: onRemove) {
                    label("Remove participant", symbol: "trash", color: Color.benah.danger)
                }
                .needsConnection()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.benah.textSecondary)
                .frame(width: circle, height: circle)
                .background(Color.benah.bgSunken, in: Circle())
                .frame(width: Self.tapSize, height: Self.tapSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6) // the row doesn't get taller for it
        .accessibilityLabel("Actions for \(name)")
    }

    private func label(_ title: String, symbol: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            icon(symbol, color)
        }
    }

    private func icon(_ symbol: String, _ color: Color) -> Image {
        let style = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        let tint = UIColor(color).resolvedColor(with: style)
        guard let image = UIImage(systemName: symbol)?.withTintColor(tint, renderingMode: .alwaysOriginal) else {
            return Image(systemName: symbol)
        }
        return Image(uiImage: image)
    }
}

/// A person's row that slides left to show their •••, with the same slide as Jam'iya's
/// SwipeButtonsRow. Sliding does nothing else: every action is in the menu.
struct PersonActionsRow<Content: View>: View {
    let id: String
    let name: String
    /// The one open row of the page.
    @Binding var openId: String?
    /// Where the open row's ••• is on the screen. A tap there opens the menu, not closes the row.
    @Binding var openButton: CGRect
    let isReminded: Bool
    var onRemind: (() -> Void)?
    var onMarkPaid: (() -> Void)?
    var onReportPaid: (() -> Void)?
    var onRemove: (() -> Void)?
    @ViewBuilder let content: Content

    /// How far the finger moved, while it's down.
    @State private var drag: CGFloat?
    @State private var button = CGRect.zero

    private var isOpen: Bool { openId == id }
    private var openWidth: CGFloat { PersonActionsMenu.tapSize + Space.s8 }
    private var offset: CGFloat {
        min(0, max(-openWidth - 24, (isOpen ? -openWidth : 0) + (drag ?? 0)))
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            PersonActionsMenu(name: name, isReminded: isReminded,
                              onRemind: closing(onRemind), onMarkPaid: closing(onMarkPaid),
                              onReportPaid: closing(onReportPaid), onRemove: closing(onRemove))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    button = frame.insetBy(dx: 0, dy: -6) // the whole tap area, see the padding above
                    if isOpen { openButton = button }
                }
                .opacity(min(1, -offset / openWidth))
                .allowsHitTesting(isOpen)
                .accessibilityHidden(!isOpen)
            content
                .background(Color.benah.bgSurface)
                .offset(x: offset)
                // Open: a tap closes it (see the page).
                .allowsHitTesting(!isOpen)
                // VoiceOver doesn't have to slide.
                .accessibilityActions {
                    if let onRemind, !isReminded { Button("Remind \(name)", action: onRemind) }
                    if let onMarkPaid { Button("Mark \(name) as paid", action: onMarkPaid) }
                    if let onReportPaid { Button("Report that \(name) was marked as paid by mistake", action: onReportPaid) }
                    if let onRemove { Button("Remove \(name)", action: onRemove) }
                }
        }
        .contentShape(Rectangle())
        .clipped()
        .gesture(LeftSwipe(isOpen: isOpen, moved: { move($0) }, ended: { end($0, speed: $1) }))
        .onChange(of: isOpen) { _, open in if open { openButton = button } }
    }

    /// The row closes when something in the menu was chosen.
    private func closing(_ action: (() -> Void)?) -> (() -> Void)? {
        guard let action else { return nil }
        return {
            withAnimation(.snappy) { openId = nil }
            action()
        }
    }

    private func move(_ distance: CGFloat) {
        if openId != nil && !isOpen { withAnimation(.snappy) { openId = nil } }
        drag = distance
    }

    private func end(_ distance: CGFloat, speed: CGFloat) {
        // Where it would come to rest decides.
        let end = (isOpen ? -openWidth : 0) + distance + speed * 0.15
        withAnimation(.snappy) {
            drag = nil
            if end < -openWidth / 2 { openId = id } else if isOpen { openId = nil }
        }
    }
}
