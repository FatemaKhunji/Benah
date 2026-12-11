// AuthScaffold.swift
// Tasks A2/A3 (Register & log in), owner: Sarah.
//
// The layout every account screen shares in Figma "01 · Account & Profile":
//   nav bar        round white back button (44 pt) ........ optional trailing link
//   content        scrolls
//   action bar     pinned to the bottom: canvas colour, thin top border, soft shadow
//
//   AuthScaffold(showsBack: true) {
//       …fields…
//   } actions: {
//       Button("Continue") { … }.buttonStyle(.benah(.primary))
//   }

import SwiftUI

struct AuthScaffold<Content: View, Actions: View, Trailing: View>: View {
    var showsBack: Bool = true
    /// false = no top bar at all (the screen draws its own, e.g. NameView's progress bar).
    var showsNavBar: Bool = true
    /// What the back chevron does; nil = go back one screen.
    var onBack: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                content()
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s24)
            .frame(maxWidth: 520)                 // phone-width column on iPad
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: Space.s8) {
            if showsNavBar {
            HStack {
                if showsBack {
                    CircleBackButton { if let onBack { onBack() } else { dismiss() } }
                }
                Spacer()
                trailing()
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
            .frame(maxWidth: 544)
            .frame(maxWidth: .infinity)
            .background(Color.benah.bgCanvas)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                actions()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, 14)
            .padding(.bottom, Space.s8)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background {
                Color.benah.bgCanvas
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.benah.borderDefault).frame(height: 1)
                    }
                    .elevation(.raised)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension AuthScaffold where Trailing == EmptyView {
    init(showsBack: Bool = true,
         showsNavBar: Bool = true,
         onBack: (() -> Void)? = nil,
         @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.init(showsBack: showsBack, showsNavBar: showsNavBar, onBack: onBack, trailing: { EmptyView() },
                  content: content, actions: actions)
    }
}

/// Figma "Icon button · back": a 44 pt white circle with a chevron and a card shadow.
struct CircleBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BenahIconView(.back, size: 20)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(width: 44, height: 44)
                .background(Color.benah.bgSurface, in: Circle())
                .elevation(.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}

/// Title + optional subtitle at the top of an account screen (Figma "Title block").
struct AuthTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A small navy text link, e.g. "Use mobile number instead" (Figma "Link").
struct AuthLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.brandNavy)
            .frame(minHeight: 44)
    }
}

/// The "العربية" link from the Figma nav bar. Arabic is task feature/arabic-rtl.
struct ArabicLanguageLink: View {
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            toasts.show("Arabic is coming soon.", tone: .info, reduceMotion: reduceMotion)
        } label: {
            Text("العربية")
                .benahFont(.arLabel)
                .foregroundStyle(Color.benah.brandNavy)
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Switch to Arabic")
    }
}

/// Account-screen field: a label above a rounded, filled box. On error the box gets a
/// red outline and the message sits right under it; otherwise an optional helper line.
/// Used by Log in and every sign-up step so they all look the same.
struct AuthBoxField<Content: View>: View {
    let label: String
    var error: String? = nil
    var helper: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .benahFont(.labelM)
                .foregroundStyle(Color.benah.textSecondary)
            content
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 56)
                .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(error == nil ? Color.benah.borderDefault : Color.benah.danger,
                                      lineWidth: error == nil ? 1 : 1.5)
                )
            if let error {
                Text(error)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            } else if let helper {
                Text(helper)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
    }
}

/// Centred outline pill, e.g. "Forgot your password?".
struct AuthPillButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .benahFont(.bodyMStrong)
            .foregroundStyle(Color.benah.textPrimary)
            .padding(.horizontal, Space.s24)
            .padding(.vertical, Space.s12)
            .overlay(Capsule().strokeBorder(Color.benah.borderStrong, lineWidth: 1))
            .contentShape(Capsule())
            .frame(maxWidth: .infinity)
    }
}
