// BackendCheckView.swift
// A developer screen that proves the backend works, step by step.
// The logic lives in BackendCheckViewModel (MVVM); this view only draws it.
// Open it from the start screen or Profile → Developer → Backend check.
//
// 📘 Learning note
// When something fails, the red message is the exact error from Firebase.
// Copy it to Claude / Google: it usually says exactly what's wrong
// (e.g. "PERMISSION_DENIED" = the security rules refused the request).

import SwiftUI

struct BackendCheckView: View {
    @Environment(AppSession.self) private var session
    @State private var viewModel: BackendCheckViewModel?

    var body: some View {
        Group {
            if let viewModel {
                content(viewModel)
            } else {
                ProgressView()
            }
        }
        .benahScreenBackground()
        .navigationTitle("Backend check")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("BackendCheck")
        .onAppear {
            if viewModel == nil { viewModel = BackendCheckViewModel(session: session) }
        }
    }

    private func content(_ viewModel: BackendCheckViewModel) -> some View {
        // @Bindable lets the text fields write into the view model's properties.
        @Bindable var viewModel = viewModel
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                HStack {
                    Text("Backend").benahFont(.title3)
                    Spacer()
                    StatusBadge(viewModel.backend.rawValue, tone: viewModel.backend == .firebase ? .success : .warning)
                }
                if viewModel.backend == .sample {
                    Text("GoogleService-Info.plist was not found, so the app uses sample data. Add the file to the Benah folder in Xcode to use Firebase.")
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textSecondary)
                }

                BenahTextField(label: "Test mobile number", text: $viewModel.phone, prefix: "+973",
                               helper: "Must be listed under 'Phone numbers for testing' in Firebase",
                               keyboard: .phonePad)
                BenahTextField(label: "Test code", text: $viewModel.code, keyboard: .numberPad)

                Button(viewModel.isRunning ? "Running…" : "Run check") {
                    Task { await viewModel.runCheck() }
                }
                .buttonStyle(.benah(.primary))
                .disabled(viewModel.isRunning)

                VStack(alignment: .leading, spacing: Space.s8) {
                    ForEach(viewModel.log) { line in
                        HStack(alignment: .top, spacing: Space.s8) {
                            BenahIconView(line.ok ? .check : .alert, size: 16)
                                .foregroundStyle(line.ok ? Color.benah.success : Color.benah.danger)
                            Text(line.text).benahFont(.caption).textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(Space.s20)
            .padding(.bottom, 100)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
    }
}

#Preview {
    NavigationStack { BackendCheckView() }
        .environment(AppSession.preview)
}
