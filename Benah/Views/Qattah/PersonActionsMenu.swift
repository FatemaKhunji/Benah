// PersonActionsMenu.swift
// The ••• at the end of a person's row in a Qattah: what the host can do for them.
// Only the actions that are possible now are in it.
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
    var onRemove: (() -> Void)?

    /// The circle, and the width every row keeps free for it.
    static let size: CGFloat = 32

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
                .frame(width: Self.size, height: Self.size)
                .background(Color.benah.bgSunken, in: Circle())
                // 44 points to tap, without a wider or taller row (see the padding below).
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-6)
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
