// JoinCodeRow.swift
// The host's join code, the same card in Jam'iya and Qattah: tapping the code or its icon
// copies it, and the icon after that shares it. Anyone with the code joins straight away.

import SwiftUI
import UIKit

struct JoinCodeRow: View {
    let code: String
    let color: Color
    let shareText: String

    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            Button {
                UIPasteboard.general.string = code
                toasts.show("Join code copied", tone: .info, reduceMotion: reduceMotion)
            } label: {
                HStack(spacing: 0) {
                    Text("Join code").benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                    Spacer(minLength: Space.s8)
                    Text(code)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .foregroundStyle(Color.benah.textPrimary)
                    icon(.copy, before: 10, after: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Copy join code")
            .accessibilityValue(code.map(String.init).joined(separator: " "))
            .accessibilityAddTraits(.isButton)
            ShareLink(item: shareText) { icon(.share, before: 0, after: 16) }
                .accessibilityLabel("Share join code")
        }
        .buttonStyle(.plain)
        // The icons are bigger to tap than they look, without a taller card.
        .padding(.vertical, -12)
        .padding(.trailing, -16)
        .benahCard()
    }

    /// The two are close together, so each one's room to tap is mostly on its outer side.
    private func icon(_ icon: BenahIcon, before: CGFloat, after: CGFloat) -> some View {
        BenahIconView(icon, size: 16).foregroundStyle(color)
            .frame(height: 44)
            .padding(.leading, before)
            .padding(.trailing, after)
            .contentShape(Rectangle())
    }
}
