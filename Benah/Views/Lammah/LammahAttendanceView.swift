// LammahAttendanceView.swift
// Figma: AttendanceChildren (_GhufranShehab_202406259), "Are you coming?"
// Task: L8 · Your attendance
//
// Yes or no, and how many children under 12 you're bringing. Saved with
// LammahService.setAttendance; the host sees the counts and costs are split by them.

import SwiftUI

struct LammahAttendanceView: View {
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var coming = true
    @State private var children = 0
    @State private var busy = false
    @State private var didLoad = false

    private var isWeighted: Bool { lammah.confirmedVenue?.cost?.split == .weighted }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Are you coming?")
                        .benahFont(.title1)
                        .foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(lammah.title)\(lammah.confirmedWhenText.map { " · \($0)" } ?? "")")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .padding(.top, Space.s16)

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
            .padding(.horizontal, Space.s20)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Your attendance")
        .navigationBarTitleDisplayMode(.inline)
        .hidesBenahTabBar()
        .safeAreaInset(edge: .bottom) {
            BottomActionBar {
                Button("Save attendance") { Task { await save() } }
                    .buttonStyle(.benah(.primary))
                    .disabled(busy)
            }
        }
        .onAppear {
            guard !didLoad, let myId = session.currentUser?.id else { return }
            didLoad = true
            coming = lammah.attendance?[myId] ?? true
            children = lammah.childrenCount[myId] ?? 0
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

    private func save() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me)
                .setAttendance(lammah.id, coming: coming, children: coming ? children : 0)
            toasts.show(coming ? "Got it, you're coming." : "Got it, you're not coming.",
                        tone: .success, reduceMotion: reduceMotion)
            dismiss()
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}
