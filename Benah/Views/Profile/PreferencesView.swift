// PreferencesView.swift
// Profile → Preferences (Figma: LanguageNotifications).
// Language and notification switches are saved in your profile (Firestore);
// Appearance is saved on this phone. Changes apply straight away, like iOS Settings.

import SwiftUI

struct PreferencesView: View {
    @Environment(AppSession.self) private var session
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .system
    @State private var viewModel: PreferencesViewModel?

    var body: some View {
        List {
            if let viewModel {
                Section {
                    Picker("Language", selection: languageBinding(viewModel)) {
                        Text("English").tag(AppUser.Language.english)
                        Text(verbatim: "العربية").tag(AppUser.Language.arabic)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Language")
                } footer: {
                    Text("Arabic screens arrive with the translation task. Your choice is saved now.")
                }

                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Notifications") {
                    ForEach(NotificationTopic.allCases) { topic in
                        Toggle(isOn: topicBinding(viewModel, topic)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(topic.title)
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Text(topic.subtitle)
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                        .tint(Color.benah.brandNavy)
                    }
                }

                Section {
                    LabeledContent {
                        Text("System")
                    } label: {
                        rowLabel("Motion", "Follows your iPhone's Reduce Motion setting")
                    }
                    LabeledContent {
                        Text("System")
                    } label: {
                        rowLabel("Text size", "Follows your iPhone text size")
                    }
                } header: {
                    Text("Accessibility")
                } footer: {
                    Text("Change these in the iPhone Settings app → Accessibility.")
                }

                if let error = viewModel.errorMessage {
                    Section {
                        Text(error).foregroundStyle(Color.benah.danger)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .navigationTitle("Preferences")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Preferences")
        .onAppear {
            if viewModel == nil { viewModel = PreferencesViewModel(session: session) }
        }
    }

    private func rowLabel(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
            Text(subtitle).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
        }
    }

    // 📘 Learning note: a custom Binding
    // A Toggle needs a Binding (get + set). Here "set" saves to the profile instead of
    // changing a local variable, and "get" reads the saved value back.
    private func topicBinding(_ viewModel: PreferencesViewModel, _ topic: NotificationTopic) -> Binding<Bool> {
        Binding(get: { viewModel.isOn(topic) },
                set: { on in Task { await viewModel.set(topic, on: on) } })
    }

    private func languageBinding(_ viewModel: PreferencesViewModel) -> Binding<AppUser.Language> {
        Binding(get: { viewModel.language },
                set: { language in Task { await viewModel.setLanguage(language) } })
    }
}

#Preview {
    NavigationStack { PreferencesView() }
        .environment(AppSession.preview)
}
