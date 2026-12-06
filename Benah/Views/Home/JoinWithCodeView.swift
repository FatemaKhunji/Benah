// JoinWithCodeView.swift
// "Join with a code" sheet, opened from the button at the top of Home (H1).
//
//   1. Type the 6-character code the host shared → "Find group"
//   2. See the group (name, host, amount / members) → "Send request"
//   3. "Request sent": the host gets a notification and approves it from their side

import SwiftUI

struct JoinWithCodeView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: JoinWithCodeViewModel?

    var body: some View {
        NavigationStack {
            Group {
                if let viewModel {
                    content(viewModel)
                } else {
                    ProgressView()
                }
            }
            .padding(Space.s20)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .benahScreenBackground()
            .navigationTitle("Join with a code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .trackScreen("JoinWithCode")
        .task {
            if viewModel == nil { viewModel = JoinWithCodeViewModel(session: session) }
        }
    }

    @ViewBuilder
    private func content(_ viewModel: JoinWithCodeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            if case .sent(let hostName) = viewModel.step {
                sent(hostName: hostName)
            } else {
                BenahTextField(label: "Join code",
                               text: Binding(get: { viewModel.code },
                                             set: { viewModel.updateCode($0) }),
                               placeholder: "e.g. FAM482",
                               error: viewModel.error)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()

                if let match = viewModel.foundMatch {
                    groupCard(match)
                    Button(viewModel.isSending ? "Sending…" : "Send request") {
                        Task { await viewModel.sendRequest() }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(viewModel.isSending)
                } else {
                    Button(viewModel.isSearching ? "Finding…" : "Find group") {
                        Task { await viewModel.search() }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(!viewModel.canSearch)
                }
            }
        }
    }

    private func groupCard(_ match: JoinWithCodeViewModel.Match) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(match.module.icon, size: 20)
                .foregroundStyle(match.module.color)
                .frame(width: 40, height: 40)
                .background(match.module.tint, in: RoundedRectangle(cornerRadius: 12.5, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(match.name)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text("\(match.module.displayName) · hosted by \(match.hostName)")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                Text(match.detail)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .benahCard()
    }

    private func sent(hostName: String) -> some View {
        VStack(spacing: Space.s16) {
            BenahIconView(.check, size: 32)
                .foregroundStyle(Color.benah.success)
                .frame(width: 72, height: 72)
                .background(Color.benah.successTint, in: Circle())
            Text("Request sent")
                .benahFont(.title2)
                .foregroundStyle(Color.benah.textPrimary)
            Text("\(hostName) will get a notification to approve your request.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            Button("Done") { dismiss() }
                .buttonStyle(.benah(.primary))
                .padding(.top, Space.s8)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.s32)
    }
}

#Preview {
    JoinWithCodeView()
        .environment(AppSession.preview)
}
