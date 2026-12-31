// StatusBadge.swift
// The Figma "Badge" component: a small pill with a dot and a label.
//
//   StatusBadge("Paid", tone: .success)
//   StatusBadge("Waiting", tone: .warning)
//   StatusBadge("Jam'iya", tone: .jamiya)
//
// Accessibility rule from the Read Me: status is always a written label plus colour,
// never colour alone. That is why the badge requires text.

import SwiftUI

enum BadgeTone: CaseIterable {
    case neutral, brand, success, warning, danger, info, jamiya, lammah, qattah

    var foreground: Color {
        let c = Color.benah
        switch self {
        case .neutral: return c.textSecondary
        case .brand: return c.brandNavy
        case .success: return c.successHomeText
        case .warning: return c.warningHomeText
        case .danger: return c.dangerHomeText
        case .info: return c.infoHomeText
        case .jamiya: return c.jamiyaHomeText
        case .lammah: return c.lammahHomeText
        case .qattah: return c.qattahHomeText
        }
    }

    var background: Color {
        let c = Color.benah
        switch self {
        case .neutral: return c.bgSunken
        case .brand: return c.navyHomeTint
        case .success: return c.successHomeTint
        case .warning: return c.warningHomeTint
        case .danger: return c.dangerHomeTint
        case .info: return c.infoHomeTint
        case .jamiya: return c.jamiyaHomeTint
        case .lammah: return c.lammahHomeTint
        case .qattah: return c.qattahHomeTint
        }
    }
}

struct StatusBadge: View {
    let text: String
    var tone: BadgeTone = .neutral
    var showsDot: Bool = true

    private var foreground: Color { tone.foreground }

    init(_ text: String, tone: BadgeTone = .neutral, showsDot: Bool = true) {
        self.text = text
        self.tone = tone
        self.showsDot = showsDot
    }

    var body: some View {
        HStack(spacing: 6) {
            if showsDot {
                Circle().fill(foreground).frame(width: 6, height: 6)
            }
            Text(text).benahFont(.captionStrong)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(tone.background, in: Capsule())
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(BadgeTone.allCases, id: \.self) { tone in
            StatusBadge("\(tone)".capitalized, tone: tone)
        }
    }
    .padding()
}
