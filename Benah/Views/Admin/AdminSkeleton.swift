// AdminSkeleton.swift
// Task X1 (Sarah Aljannusani): grey placeholder rows while an admin list loads, instead of
// a spinner, so the screen keeps its shape and the rows appear in place.

import SwiftUI

struct AdminSkeletonRows: View {
    var count = 4

    var body: some View {
        // Pulsing grey shapes, the same as the Jam'iya and Qattah screens (30 Dec, Sarah).
        ForEach(0..<count, id: \.self) { _ in
            HStack(spacing: Space.s12) {
                SkeletonBlock(width: 40, height: 40, cornerRadius: 10)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 160, height: 14)
                    SkeletonBlock(width: 110, height: 11)
                }
                Spacer()
                SkeletonBlock(width: 56, height: 22, cornerRadius: 11)
            }
            .padding(.vertical, 4)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
