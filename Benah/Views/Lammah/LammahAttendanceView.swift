// LammahAttendanceView.swift
// Figma: AttendanceChildren (_GhufranShehab_202406259)
// Task: L8 · Children
//
// The one question on the confirmed-plan page (LammahPlanView): are you bringing children
// (under the age the host set, or 12), and how many. Everyone in the Lammah is counted as coming. LammahPlanView saves
// the answer with LammahService.setChildren; the host sees the counts and costs are split by them.

import SwiftUI

struct LammahAttendanceForm: View {
    @Binding var hasKids: Bool
    @Binding var children: Int
    /// Costs are weighted: a child under the age limit pays half a share.
    var isWeighted: Bool = false
    /// Who counts as a child: younger than this.
    var childAgeLimit = VenueCost.defaultChildAgeLimit

    /// What the card shows: 0 until a child is added.
    private var count: Int { hasKids ? children : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Are you bringing children?")
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Only include children under \(childAgeLimit).")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }

            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .child, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Children")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(count == 0 ? "None" : "\(count) \(count == 1 ? "child" : "children")")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: Space.s8)
                    stepper
                }
                if isWeighted {
                    Text("Costs are weighted: a child under \(childAgeLimit) pays half a share.")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
            }
            .benahCard()
        }
    }

    private func setCount(_ number: Int) {
        children = number
        hasKids = number > 0
    }

    private var stepper: some View {
        HStack(spacing: Space.s8) {
            stepButton(.minus, label: "Fewer children", enabled: count > 0) { setCount(count - 1) }
            Text("\(count)")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(minWidth: 24)
                .accessibilityLabel("\(count) children")
            stepButton(.plus, label: "More children", enabled: count < 10) { setCount(count + 1) }
        }
    }

    private func stepButton(_ icon: BenahIcon, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BenahIconView(icon, size: 14)
                .foregroundStyle(enabled ? Color.benah.textPrimary : Color.benah.textTertiary)
                .frame(width: 36, height: 36)
                .background(Color.benah.bgSunken, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
