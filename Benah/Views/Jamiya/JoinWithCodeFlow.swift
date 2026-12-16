// JoinWithCodeFlow.swift
// Figma: JoinWithCodeYousif, JoinWithCodeNotFoundYousif, JoinWithCodeRetryYousif, JoinPreviewYousif,
//        RequestSentYousif, JoinWithCodeFatimaNewAccount, JoinPreviewFatimaOfficeCircle, RequestSentFatima
//        (all _FatimaAlrafaei_202406461)
// Task: J5 · Join with code & request
//
// Enter code → preview the Jam'iya → agree to the terms → you're in.
// No host approval: sharing the code is the host's approval.
// Opened from Home ("Join with code"), the one place to join any module with a code.
// Today codes are looked up in Jam'iya; Lammah can add its own lookup in `findJamiya()`.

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
    @State private var showAgreement = false
    /// Small box while typing the code; full height once a group is found.
    @State private var detent: PresentationDetent = JoinWithCodeFlow.compact
    @FocusState private var codeFocused: Bool

    static let compact = PresentationDetent.height(250)

    private var names: MemberNames { MemberNames.shared }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }

    var body: some View {
        Group {
            if stage == .enterCode { compactBox } else { fullFlow }
        }
        .presentationDetents([JoinWithCodeFlow.compact, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .onChange(of: stage) { _, newStage in
            withAnimation(.snappy) { detent = newStage == .enterCode ? JoinWithCodeFlow.compact : .large }
        }
        .sheet(isPresented: $showAgreement) {
            JamiyaTermsSheet(purpose: .join) { Task { await sendRequest() } }
        }
    }

    // MARK: - Small box: just the code and a button

    private var compactBox: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Join with code")
                .benahFont(.title3)
                .foregroundStyle(Color.benah.textPrimary)
                .accessibilityAddTraits(.isHeader)
            TextField("FAM-9X2K", text: $code)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(Color.benah.textPrimary)
                .tint(Color.benah.brandNavy)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($codeFocused)
                .onSubmit { Task { await findJamiya() } }
                .onChange(of: code) { _, _ in codeError = nil }
                .padding(.horizontal, Space.s16)
                .frame(height: 52)
                .background(Color.benah.bgSunken, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .strokeBorder(codeError == nil ? Color.clear : Color.benah.danger, lineWidth: 1.5)
                }
                .accessibilityLabel("Join code")
            if let codeError {
                Text(codeError).benahFont(.caption).foregroundStyle(Color.benah.danger)
            }
            Button {
                Task { await findJamiya() }
            } label: {
                if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Find") }
            }
            .buttonStyle(.benah(.primary))
            .disabled(isWorking)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.benah.bgCanvas)
        .onAppear { codeFocused = true }
    }

    // MARK: - Full height: preview and "you're in"

    private var fullFlow: some View {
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
            Text("Ask the host for their code. We'll find the group it belongs to.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            BenahTextField(label: "Join code", text: $code, placeholder: "J-7K2Q9", isRequired: true, error: codeError)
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
                NoticeCard(icon: .info, title: "You'll join straight away",
                           message: "Then choose your turn.", tone: .info)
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
            Text("You're in")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
            Text("You've joined \(jamiya.name). Open it from the Jam'iya tab to choose your turn.")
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
                    // Terms are agreed once per account (create or join).
                    if session.hasAcceptedTerms { Task { await sendRequest() } } else { showAgreement = true }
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
                codeError = "No group found with this code."
            }
        } catch {
            codeError = "Couldn't check the code."
        }
    }

    private func sendRequest() async {
        guard let service, let found else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await service.joinWithCode(found.id)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            stage = .sent
        } catch {
            sendError = error.localizedDescription
        }
    }
}
