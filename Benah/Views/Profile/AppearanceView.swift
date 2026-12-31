// AppearanceView.swift
// Profile → Appearance: System, Light or Dark, each with a small picture of Benah in that look.
// Saved on this phone, and applied straight away.
// Administrators open the same page from their Profile, with a picture of their Overview.
//
// 📘 Learning note: one picture, two looks
// The picture is drawn with Benah's own colours, which have a light and a dark version.
// `.environment(\.colorScheme, .dark)` tells only that picture to use the dark ones,
// whatever the rest of the app is showing. System shows half of each.

import SwiftUI

struct AppearanceView: View {
    /// true: the small pictures show the admin Overview instead of the member Home.
    var isAdmin = false
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s16) {
                HStack(alignment: .top, spacing: Space.s12) {
                    ForEach(AppAppearance.allCases) { option in
                        AppearanceOption(option: option, isAdmin: isAdmin, isSelected: option == appearance) { appearance = option }
                    }
                }
                Text("System follows your iPhone's own setting.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(Space.s20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Appearance")
    }
}

/// One choice: the picture, its name, and a tick on the chosen one.
private struct AppearanceOption: View {
    let option: AppAppearance
    let isAdmin: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.s12) {
                picture
                    .aspectRatio(0.5, contentMode: .fit)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(isSelected ? Color.benah.brandNavy : Color.benah.borderStrong,
                                           lineWidth: isSelected ? 3 : 1)
                    }
                    .accessibilityHidden(true)
                Text(option.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.benah.brandNavy : Color.benah.borderStrong)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    @ViewBuilder
    private var miniScreen: some View {
        if isAdmin { MiniAdminOverview() } else { MiniHome() }
    }

    @ViewBuilder
    private var picture: some View {
        switch option {
        case .light: miniScreen.environment(\.colorScheme, .light)
        case .dark: miniScreen.environment(\.colorScheme, .dark)
        case .system:
            miniScreen.environment(\.colorScheme, .light)
                .overlay {
                    miniScreen.environment(\.colorScheme, .dark)
                        // Only the right half.
                        .mask {
                            HStack(spacing: 0) {
                                Color.clear
                                Color.black
                            }
                        }
                }
        }
    }
}

/// A tiny Home screen: a title, the three modules, a few rows and the tab bar.
private struct MiniHome: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    line(Color.benah.textSecondary, width: 20, height: 3)
                    line(Color.benah.textPrimary, width: 38, height: 6)
                }
                Spacer(minLength: 0)
                Circle().fill(Color.benah.brandNavy).frame(width: 14, height: 14)
            }
            HStack(spacing: 4) {
                tile(.jamiya)
                tile(.qattah)
                tile(.lammah)
            }
            row(Color.benah.jamiya)
            row(Color.benah.qattah)
            row(Color.benah.lammah)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index == 0 ? Color.benah.brandNavy : Color.benah.borderStrong)
                        .frame(width: 6, height: 6)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 18)
            .background(Color.benah.bgSurface, in: Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgCanvas)
    }

    private func line(_ color: Color, width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(color).frame(width: width, height: height)
    }

    private func tile(_ module: Module) -> some View {
        BenahIconView(module.icon, size: 12)
            .foregroundStyle(module.color)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(module.homeTint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func row(_ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                line(Color.benah.textPrimary, width: 32, height: 3)
                line(Color.benah.textSecondary, width: 22, height: 2)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// A tiny admin Overview: the greeting, "Needs you", the six number tiles and the five tabs.
private struct MiniAdminOverview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    line(Color.benah.brandNavy, width: 24, height: 3)
                    line(Color.benah.textPrimary, width: 42, height: 6)
                }
                Spacer(minLength: 0)
                BenahIconView(.bell, size: 10)
                    .foregroundStyle(Color.benah.brandNavy)
                    .frame(width: 16, height: 16)
                    .background(Color.benah.bgSurface, in: Circle())
            }
            // Needs you
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.benah.brandNavyTint)
                    .frame(width: 11, height: 11)
                VStack(alignment: .leading, spacing: 3) {
                    line(Color.benah.textPrimary, width: 40, height: 3)
                    line(Color.benah.textSecondary, width: 28, height: 2)
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            // The numbers
            VStack(spacing: 5) {
                HStack(spacing: 5) {
                    tile(.users, color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint)
                    tile(.ban, color: Color.benah.danger, tint: Color.benah.dangerTint)
                }
                HStack(spacing: 5) {
                    tile(.jamiya, color: Color.benah.jamiya, tint: Module.jamiya.homeTint)
                    tile(.jamiya, color: Color.benah.jamiya, tint: Module.jamiya.homeTint)
                }
                HStack(spacing: 5) {
                    tile(.lammah, color: Color.benah.lammah, tint: Module.lammah.homeTint)
                    tile(.qattah, color: Color.benah.qattah, tint: Module.qattah.homeTint)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    Circle()
                        .fill(index == 0 ? Color.benah.brandNavy : Color.benah.borderStrong)
                        .frame(width: 6, height: 6)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 18)
            .background(Color.benah.bgSurface, in: Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.benah.bgCanvas)
    }

    private func line(_ color: Color, width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(color).frame(width: width, height: height)
    }

    /// A small icon square and a number.
    private func tile(_ icon: BenahIcon, color: Color, tint: Color) -> some View {
        HStack(spacing: 4) {
            BenahIconView(icon, size: 9)
                .foregroundStyle(color)
                .frame(width: 14, height: 14)
                .background(tint, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            line(Color.benah.textPrimary, width: 12, height: 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .frame(height: 26)
        .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

#Preview {
    NavigationStack { AppearanceView() }
}

#Preview("Admin") {
    NavigationStack { AppearanceView(isAdmin: true) }
}
