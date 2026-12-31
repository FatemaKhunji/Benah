// StateViews.swift
// Empty, loading (skeleton) and error views shared by every screen (task F4).
//
//   EmptyStateView(icon: .jamiya, module: .jamiya,
//                  title: "No Jam'iya yet",
//                  message: "Start a savings circle with people you trust, or join one with a code from the host.",
//                  primary: ("Create a Jam'iya", { … }),
//                  secondary: ("Join with a code", { … }))
//
//   ErrorStateView(message: error) { await viewModel.reload() }
//
//   SkeletonBlock(height: 114)                   // one grey placeholder block
//   SkeletonList()                               // a ready-made list skeleton
//
//   LoadStateView(viewModel.state) { items in List(items) { … } }
//       empty: { EmptyStateView(…) }
//       retry: { await viewModel.reload() }

import SwiftUI

// MARK: - Empty

struct EmptyStateView: View {
    typealias Action = (title: LocalizedStringKey, perform: () -> Void)

    let icon: BenahIcon
    var module: Module? = nil
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var primary: Action? = nil
    var secondary: Action? = nil
    /// Greys out the main button (e.g. restricted, or an admin paused creating) so it
    /// doesn't look like it can be pressed (30 Dec, Sarah).
    var primaryDisabled = false
    /// The same for the second button, e.g. "Join with a code" (31 Dec).
    var secondaryDisabled = false

    private var tint: Color { module?.tint ?? Color.benah.brandNavyTint }
    private var iconColor: Color { module?.color ?? Color.benah.brandNavy }

    var body: some View {
        VStack(spacing: Space.s16) {
            // Figma: 140 pt tile (radius 44) → white circle 84 pt → icon 40 pt
            RoundedRectangle(cornerRadius: 44, style: .continuous)
                .fill(tint)
                .frame(width: 140, height: 140)
                .overlay {
                    Circle().fill(Color.benah.bgSurface).frame(width: 84, height: 84)
                    BenahIconView(icon, size: 40).foregroundStyle(iconColor)
                }
                .accessibilityHidden(true)

            Text(title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.center)

            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)

            if let primary {
                Button(primary.title, action: primary.perform)
                    .buttonStyle(.benah(.primary))
                    .disabled(primaryDisabled)
                    .padding(.top, Space.s8)
            }
            if let secondary {
                Button(secondary.title, action: secondary.perform)
                    .buttonStyle(.benah(.secondary))
                    .disabled(secondaryDisabled)
            }
        }
        .padding(.horizontal, Space.s20)
        .padding(.vertical, 48)
        .frame(maxWidth: 480) // stays readable on iPad
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Start page

/// The Jam'iya, Lammah and Qattah tabs when there is nothing in them yet: the module's icon in a
/// small tile, a headline, one line, and the two ways to start.
struct ModuleStartView: View {
    let module: Module
    let title: String
    let message: String
    let createTitle: String
    let onCreate: () -> Void
    let onJoin: () -> Void

    @Environment(AppSession.self) private var session

    /// Greyed out when my account is restricted or an admin paused it for me.
    private func isOff(_ action: PauseAction) -> Bool {
        session.isLimited || FeatureFlags.shared.blocks(module, action)
    }

    var body: some View {
        VStack(spacing: Space.s16) {
            BenahIconView(module.icon, size: 40)
                .foregroundStyle(module.color)
                .frame(width: 72, height: 72)
                .background(module.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            VStack(spacing: Space.s8) {
                Button(createTitle, action: onCreate)
                    .buttonStyle(.benah(.primary))
                    .disabled(isOff(.create))
                Button("Join with a code", action: onJoin)
                    .buttonStyle(.benah(.secondary))
                    .disabled(isOff(.join))
            }
            .padding(.top, Space.s8)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 460)
        .padding(.horizontal, Space.s16)
    }
}

// MARK: - Error

struct ErrorStateView: View {
    let message: String
    var retry: (() async -> Void)? = nil

    @State private var isRetrying = false

    var body: some View {
        VStack(spacing: Space.s16) {
            BenahIconView(.alert, size: 40)
                .foregroundStyle(Color.benah.danger)
                .frame(width: 84, height: 84)
                .background(Color.benah.dangerTint, in: Circle())
                .accessibilityHidden(true)

            Text("Something went wrong")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)

            Text(message)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)

            if let retry {
                Button(isRetrying ? "Trying again…" : "Try again") {
                    Task {
                        isRetrying = true
                        await retry()
                        isRetrying = false
                    }
                }
                .buttonStyle(.benah(.secondary))
                .disabled(isRetrying)
            }
        }
        .padding(Space.s20)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Loading (skeleton)

/// A grey placeholder block that gently pulses (Figma "00b · Skeleton loading").
/// With Reduce Motion on, it stays still.
struct SkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 16
    var cornerRadius: CGFloat = Radius.sm

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.benah.bgSunken)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .skeletonPulse()
    }
}

private struct SkeletonPulseModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            // Only the opacity repeats. (`withAnimation` here also caught the layout change
            // when the page arrived, and the whole page kept drifting up and down.)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                $0.opacity(dim ? 0.45 : 1)
            }
            .onAppear {
                guard !reduceMotion else { return }
                dim = true
            }
    }
}

extension View {
    /// Pulses between full and half opacity, like the Figma "-Pulse" frames.
    func skeletonPulse() -> some View { modifier(SkeletonPulseModifier()) }
}

/// A generic skeleton: header + a few cards. Good default while a list loads.
struct SkeletonList: View {
    var rows: Int = 3

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            HStack(spacing: Space.s12) {
                SkeletonBlock(width: 40, height: 40, cornerRadius: 20)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 90, height: 12)
                    SkeletonBlock(width: 150, height: 18)
                }
            }
            ForEach(0..<rows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: Space.s8) {
                    SkeletonBlock(width: 160, height: 18)
                    SkeletonBlock(height: 14)
                    SkeletonBlock(width: 220, height: 14)
                }
                .benahCard()
            }
        }
        .padding(Space.s20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// One row that isn't loaded yet: a round picture (or a small icon square) and two lines.
/// For lists of people or groups.
struct SkeletonRow: View {
    var iconSize: CGFloat = 40
    /// nil = round, like an avatar.
    var iconRadius: CGFloat? = nil

    var body: some View {
        HStack(spacing: Space.s12) {
            SkeletonBlock(width: iconSize, height: iconSize, cornerRadius: iconRadius ?? iconSize / 2)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 130, height: 14)
                SkeletonBlock(width: 80, height: 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

// MARK: - All four states in one

/// Shows the skeleton, the content, the empty state or the error, depending on `state`.
struct LoadStateView<Value, Content: View, Empty: View, Loading: View>: View {
    let state: LoadState<Value>
    let content: (Value) -> Content
    let empty: () -> Empty
    let loading: () -> Loading
    var retry: (() async -> Void)?

    init(_ state: LoadState<Value>,
         retry: (() async -> Void)? = nil,
         @ViewBuilder content: @escaping (Value) -> Content,
         @ViewBuilder empty: @escaping () -> Empty,
         @ViewBuilder loading: @escaping () -> Loading = { SkeletonList() }) {
        self.state = state
        self.retry = retry
        self.content = content
        self.empty = empty
        self.loading = loading
    }

    var body: some View {
        switch state {
        case .loading: loading()
        case .loaded(let value): content(value)
        case .empty: empty()
        case .failed(let message): ErrorStateView(message: message, retry: retry)
        }
    }
}

#Preview("Empty") {
    EmptyStateView(icon: .jamiya, module: .jamiya,
                   title: "No Jam'iya yet",
                   message: "Start a savings circle with people you trust, or join one with a code from the host.",
                   primary: ("Create a Jam'iya", {}),
                   secondary: ("Join with a code", {}))
        .benahScreenBackground()
}

#Preview("Error") {
    ErrorStateView(message: "The internet connection appears to be offline.") {}
}

#Preview("Skeleton") {
    SkeletonList().benahScreenBackground()
}
