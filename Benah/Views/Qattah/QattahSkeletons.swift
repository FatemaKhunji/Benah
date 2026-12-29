// QattahSkeletons.swift
// What Qattah shows while it loads: grey blocks in the same places as the real page, so
// nothing jumps when the data arrives.

import SwiftUI

/// The home: a section title and three cards.
struct QattahHomeSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            SkeletonBlock(width: 130, height: 12)
                .padding(.top, Space.s16)
            ForEach(0..<3, id: \.self) { _ in QattahCardSkeleton() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// The shape of `QattahCard`.
private struct QattahCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                SkeletonBlock(width: 44, height: 44, cornerRadius: 12)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 110, height: 16)
                    SkeletonBlock(width: 80, height: 12)
                }
                Spacer(minLength: Space.s4)
                VStack(alignment: .trailing, spacing: 6) {
                    SkeletonBlock(width: 90, height: 18)
                    SkeletonBlock(width: 60, height: 12)
                }
            }
            SkeletonBlock(height: 6, cornerRadius: 3)
            HStack(spacing: Space.s4) {
                ForEach(0..<3, id: \.self) { _ in SkeletonBlock(width: 24, height: 24, cornerRadius: 12) }
                SkeletonBlock(width: 90, height: 12)
                Spacer(minLength: Space.s4)
                SkeletonBlock(width: 48, height: 24, cornerRadius: 12)
            }
        }
        .benahCard()
    }
}

/// One Qattah: the icon and title, the amount, then the people.
struct QattahDetailSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Space.s20) {
                VStack(spacing: Space.s8) {
                    SkeletonBlock(width: 56, height: 56, cornerRadius: Radius.md)
                    SkeletonBlock(width: 160, height: 26)
                    SkeletonBlock(width: 200, height: 14)
                }
                .frame(maxWidth: .infinity)
                HStack {
                    SkeletonBlock(width: 150, height: 26)
                    Spacer()
                    SkeletonBlock(width: 60, height: 24, cornerRadius: 12)
                }
                .benahCard()
                VStack(alignment: .leading, spacing: Space.s12) {
                    SkeletonBlock(width: 110, height: 18)
                    ForEach(0..<4, id: \.self) { _ in
                        QattahPersonSkeleton()
                        Divider()
                    }
                }
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// One person whose name isn't loaded yet.
struct QattahPersonSkeleton: View {
    var body: some View {
        HStack(spacing: Space.s12) {
            SkeletonBlock(width: 40, height: 40, cornerRadius: 20)
            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 120, height: 14)
                SkeletonBlock(width: 70, height: 12)
            }
            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
