// LammahAttendanceView.swift
// Figma: AttendanceChildren (_GhufranShehab_202406259)
// Task: L8 · Children
//
// The one question on the confirmed-plan page (LammahPlanView): are you bringing children
// under 12, and how many. Everyone in the Lammah is counted as coming. LammahPlanView saves
// the answer with LammahService.setChildren; the host sees the counts and costs are split by them.

import SwiftUI

struct LammahAttendanceForm: View {
    @Binding var hasKids: Bool
    @Binding var children: Int
    /// Costs are weighted: a child under 12 pays half a share.
    var isWeighted: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Are you bringing any children?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            option("No children", icon: .user, isSelected: !hasKids) { hasKids = false }
            option("Yes, I'm bringing children", icon: .child, isSelected: hasKids) {
                hasKids = true
                if children < 1 { children = 1 }
            }

            if hasKids {
                VStack(alignment: .leading, spacing: Space.s12) {
                    HStack(spacing: Space.s12) {
                        LammahIconTile(icon: .child, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Children under 12")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("How many are you bringing?")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer(minLength: Space.s8)
                        stepper
                    }
                    if isWeighted {
                        Text("Costs are weighted: a child under 12 pays half a share.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                }
                .benahCard()
            }
        }
    }

    private var stepper: some View {
        HStack(spacing: Space.s8) {
            stepButton(.minus, label: "Fewer children", enabled: children > 1) { children -= 1 }
            Text("\(children)")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .frame(minWidth: 24)
                .accessibilityLabel("\(children) children")
            stepButton(.plus, label: "More children", enabled: children < 10) { children += 1 }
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

    private func option(_ title: String, icon: BenahIcon, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                LammahIconTile(icon: icon, size: 40)
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: Space.s8)
                if isSelected {
                    BenahIconView(.check, size: 16).foregroundStyle(Color.benah.lammah)
                }
            }
            .benahCard()
            .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .stroke(isSelected ? Color.benah.lammah : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
