// AboutBenahView.swift
// Profile → About Benah: the logo and version, what Benah is for, what Jam'iya,
// Lammah and Qattah do, and the team that made it.
//
// 📘 Learning note: the version number
// `Bundle.main.infoDictionary` holds the values from the app's settings. The version
// shown here is "CFBundleShortVersionString", the same number you see in Xcode.

import SwiftUI

struct AboutBenahView: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s24) {
                header
                description
                modules
                project
            }
            .padding(Space.s20)
            .padding(.bottom, 80) // room for the floating tab bar
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .benahScreenBackground()
        .navigationTitle("About Benah")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("About Benah")
    }

    // MARK: Pieces

    private var header: some View {
        VStack(spacing: Space.s8) {
            Image("LaunchLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(verbatim: "Benah · بينّه")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Version \(version)")
                .benahFont(.caption)
                .foregroundStyle(Color.benah.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var description: some View {
        Text("Benah helps friends and family handle shared money together. Everyone in a group can see who has paid, what is due and when, so nobody has to chase anyone or keep the numbers in a chat.")
            .benahFont(.bodyM)
            .foregroundStyle(Color.benah.textSecondary)
            .multilineTextAlignment(.center)
    }

    private var modules: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("What you can do")
            card {
                moduleRow(module: .jamiya, icon: .jamiya, title: "Jam'iya",
                          text: "A savings circle. Everyone pays every month, and each month one member receives the whole pot.")
                Divider()
                moduleRow(module: .lammah, icon: .lammah, title: "Lammah",
                          text: "Plan a get-together. Find a date and a place that everyone can make.")
                Divider()
                moduleRow(module: .qattah, icon: .qattah, title: "Qattah",
                          text: "Split a bill or collect money from a group, fairly and clearly.")
            }
        }
    }

    private var project: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            sectionTitle("Made by")
            card {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Benah Team")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text("Fatima Ahmed, Fatema A. Husain, Fatima Alrafaei, Sarah Aljannusani and Ghufran Shehab")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.s12)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .benahFont(.labelM)
            .foregroundStyle(Color.benah.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Space.s16)
            .background(Color.benah.bgSurface,
                        in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private func moduleRow(module: Module, icon: BenahIcon, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(icon, size: 20)
                .foregroundStyle(module.color)
                .frame(width: 32, height: 32)
                .background(module.tint,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(text)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.s12)
    }
}
