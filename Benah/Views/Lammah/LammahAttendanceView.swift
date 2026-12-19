// LammahAttendanceView.swift
// Figma: AttendanceChildren (_GhufranShehab_202406259), "Are you coming?"
// Task: L8 · Your attendance
//
// The "Are you coming?" part of the confirmed-plan page (LammahPlanView): yes or no, and how
// many children under 12 you're bringing. It sits on the same page as the Lammah's details
// and costs, so there is no separate screen. LammahPlanView holds the answer and saves it
// with LammahService.setAttendance; the host sees the counts and costs are split by them.

import SwiftUI

struct LammahAttendanceForm: View {
    @Binding var coming: Bool
    @Binding var children: Int
    /// Costs are weighted: a child under 12 pays half a share.
    var isWeighted: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Are you coming?")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)

            option("Yes, I'm coming", icon: .check, isSelected: coming) { coming = true }
            option("No, I can't make it", icon: .close, isSelected: !coming) { coming = false }

            if coming {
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
            stepButton(.minus, label: "Fewer children", enabled: children > 0) { children -= 1 }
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
