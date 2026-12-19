// NotificationBell.swift
// The single "Notification bell" component used on every Home screen:
// a 44 pt round button with a red unread-count badge.
//
//   NotificationBell(unreadCount: 5) { openNotifications() }

import SwiftUI

struct NotificationBell: View {
    let unreadCount: Int
    /// Small blue round tile, like the + on the module tabs (Home's header).
    var tinted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BenahIconView(.bell, size: tinted ? 18 : 22)
                .foregroundStyle(tinted ? Color.benah.brandNavy : Color.benah.textPrimary)
                .frame(width: tinted ? 36 : 44, height: tinted ? 36 : 44)
                .background(tinted ? Color.benah.brandNavyTint : Color.benah.bgSurface, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if unreadCount > 0 {
                        Text(unreadCount > 9 ? "9+" : "\(unreadCount)")
                            .benahFont(.labelS)
                            .foregroundStyle(Color.benah.textOnBrand)
                            .padding(.horizontal, 6)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(Color.benah.danger, in: Capsule())
                            .offset(x: 4, y: -4)
                    }
                }
                .frame(width: 44, height: 44) // same tap area either way
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Notifications")
        .accessibilityValue(unreadCount > 0 ? "\(unreadCount) unread" : "No unread")
    }
}

#Preview {
    HStack(spacing: 24) {
        NotificationBell(unreadCount: 5) {}
        NotificationBell(unreadCount: 0) {}
    }
    .padding()
    .background(Color.benah.bgCanvas)
}
