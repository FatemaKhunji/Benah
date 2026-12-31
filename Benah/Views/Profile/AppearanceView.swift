// AppearanceView.swift
// Profile → Appearance: System, Light or Dark, each with a small picture of Benah in that look.
// Saved on this phone, and applied straight away.
//
// 📘 Learning note: one picture, two looks
// The picture is drawn with Benah's own colours, which have a light and a dark version.
// `.environment(\.colorScheme, .dark)` tells only that picture to use the dark ones,
// whatever the rest of the app is showing. System shows half of each.

import SwiftUI

struct AppearanceView: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s16) {
                HStack(alignment: .top, spacing: Space.s12) {
                    ForEach(AppAppearance.allCases) { option in
                        AppearanceOption(option: option, isSelected: option == appearance) { appearance = option }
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
    private var picture: some View {
        switch option {
        case .light: MiniHome().environment(\.colorScheme, .light)
        case .dark: MiniHome().environment(\.colorScheme, .dark)
        case .system:
            MiniHome().environment(\.colorScheme, .light)
                .overlay {
                    MiniHome().environment(\.colorScheme, .dark)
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

#Preview {
    NavigationStack { AppearanceView() }
}
