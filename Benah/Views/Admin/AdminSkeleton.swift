// AdminSkeleton.swift
// Task X1 (Sarah Aljannusani): grey placeholder rows while an admin list loads, instead of
// a spinner, so the screen keeps its shape and the rows appear in place.

import SwiftUI

struct AdminSkeletonRows: View {
    var count = 4

    var body: some View {
        ForEach(0..<count, id: \.self) { _ in
            HStack(spacing: Space.s12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.benah.borderDefault)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("A report about a group")
                        .benahFont(.bodyMStrong)
                    Text("Family circle · 2 days ago")
                        .benahFont(.caption)
                }
                Spacer()
            }
            .redacted(reason: .placeholder)
            .padding(.vertical, 2)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
