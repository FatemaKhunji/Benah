// JoinWithCodeFlow.swift
// Figma: JoinWithCodeYousif, JoinWithCodeNotFoundYousif, JoinWithCodeRetryYousif, JoinPreviewYousif,
//        RequestSentYousif, JoinWithCodeFatimaNewAccount, JoinPreviewFatimaOfficeCircle, RequestSentFatima
//        (all _FatimaAlrafaei_202406461)
// Task: J5 · Join with code & request
//
// Enter code → preview the Jam'iya → send a join request → the host approves it.

import SwiftUI

struct JoinWithCodeFlow: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    enum Stage { case enterCode, preview, sent }

    @State private var stage: Stage = .enterCode
    @State private var code = ""
    @State private var codeError: String?
    @State private var found: Jamiya?
    @State private var isWorking = false
    @State private var sendError: String?

    private var names: MemberNames { MemberNames.shared }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    switch stage {
                    case .enterCode: enterCode
                    case .preview: if let found { preview(found) }
                    case .sent: if let found { sent(found) }
                    }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s24)
            }
            .benahScreenBackground()
            .navigationTitle("Join with a code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if stage == .preview {
                        Button { stage = .enterCode } label: { BenahIconView(.back, size: 18) }
                            .accessibilityLabel("Back")
                    } else {
                        Button { dismiss() } label: { BenahIconView(.close, size: 18) }
                            .accessibilityLabel("Close")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
    }

    // MARK: - Stages

    private var enterCode: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Enter a join code")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Ask the host for their code. The host reviews your request before you join.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            BenahTextField(label: "Join code", text: $code, placeholder: "FAM-9X2K", isRequired: true, error: codeError)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onSubmit { Task { await findJamiya() } }
        }
    }

    private func preview(_ jamiya: Jamiya) -> some View {
        let hostName = names.name(jamiya.hostId)
        let myId = session.currentUser?.id
        let alreadyIn = myId.map { jamiya.memberIds.contains($0) } ?? false

        return VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    AvatarView(initials: hostName.initials)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hosted by \(hostName)").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text("Code \(jamiya.joinCode)").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
                Text(jamiya.name).benahFont(.title1).foregroundStyle(Color.benah.jamiya)
                if !jamiya.description.isEmpty {
                    Text(jamiya.description).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.jamiyaTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            VStack(spacing: Space.s12) {
                InfoRow(label: "Monthly contribution", value: jamiya.monthlyContribution.formatted())
                InfoRow(label: "Contributing members", value: "\(jamiya.memberCount)")
                InfoRow(label: "Expected payout per turn", value: jamiya.payout.formatted())
                InfoRow(label: "Frequency", value: "Monthly")
                InfoRow(label: "Places left", value: "\(jamiya.openPlaces) of \(jamiya.memberCount)")
            }
            .benahCard()

            if alreadyIn {
                NoticeCard(icon: .info, title: "You're already in \(jamiya.name)", tone: .info)
            } else if jamiya.status != .waiting {
                NoticeCard(icon: .alert, title: "This Jam'iya has already started",
                           message: "New members can only join before the host starts it.", tone: .warning)
            } else if jamiya.isFull {
                NoticeCard(icon: .alert, title: "This Jam'iya is full",
                           message: "Ask \(hostName) if a place opens up.", tone: .warning)
            } else {
                NoticeCard(icon: .info,
                           title: "\(hostName.split(separator: " ").first.map(String.init) ?? hostName) will review your request",
                           message: "You can choose a turn once you are approved.", tone: .info)
            }
            if let sendError {
                Text(sendError).benahFont(.caption).foregroundStyle(Color.benah.danger)
            }
        }
    }

    private func sent(_ jamiya: Jamiya) -> some View {
        VStack(spacing: Space.s16) {
            BenahIconView(.check, size: 36)
                .foregroundStyle(Color.benah.success)
                .frame(width: 80, height: 80)
                .background(Color.benah.successTint, in: Circle())
                .padding(.top, Space.s32)
            Text("Request sent")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
            Text("Your request to join \(jamiya.name) has been sent. Please wait for \(names.name(jamiya.hostId)) to approve it. We'll notify you.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            switch stage {
            case .enterCode:
                Button {
                    Task { await findJamiya() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Find Jam'iya") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
            case .preview:
                Button {
                    Task { await sendRequest() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Join") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking || !canJoin)
            case .sent:
                Button("Done") { dismiss() }
                    .buttonStyle(.benah(.primary))
            }
        }
    }

    private var canJoin: Bool {
        guard let found, let myId = session.currentUser?.id else { return false }
        return found.status == .waiting && !found.isFull && !found.memberIds.contains(myId)
    }

    // MARK: - Actions

    private func findJamiya() async {
        guard let service else { return }
        guard !JamiyaService.normalised(code).isEmpty else {
            codeError = "Enter the code the host shared"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            if let jamiya = try await service.find(code: code) {
                await names.load([jamiya.hostId], from: session.store)
                found = jamiya
                codeError = nil
                sendError = nil
                stage = .preview
            } else {
                codeError = "No Jam'iya found with this code. Check it with the host and try again."
            }
        } catch {
            codeError = "Couldn't check the code. Try again"
        }
    }

    private func sendRequest() async {
        guard let service, let found else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.requestToJoin(found)
            stage = .sent
        } catch {
            sendError = error.localizedDescription
        }
    }
}

#Preview {
    JoinWithCodeFlow()
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
