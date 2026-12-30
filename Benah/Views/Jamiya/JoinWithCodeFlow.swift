// JoinWithCodeFlow.swift
// Figma: JoinWithCodeYousif, JoinWithCodeNotFoundYousif, JoinWithCodeRetryYousif, JoinPreviewYousif,
//        RequestSentYousif, JoinWithCodeFatimaNewAccount, JoinPreviewFatimaOfficeCircle, RequestSentFatima
//        (all _FatimaAlrafaei_202406461)
// Task: J5 · Join with code & request
//
// Jam'iya: enter code → preview → agree to the rules (the first time) → the Jam'iya opens.
// Lammah: enter code → preview → you're in → "Open".
// No host approval: sharing the code is the host's approval.
// Opened from the + menu in the Jam'iya and Lammah tabs. Any code works in either:
// the code says which module it belongs to, and the group opens in that tab.
// Qattah has no join codes.

import SwiftUI

struct JoinWithCodeFlow: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `.sent` is the "You're in" page, used by Lammah only.
    enum Stage { case enterCode, preview, sent }

    @State private var stage: Stage = .enterCode
    @State private var code = ""
    @State private var codeError: String?
    /// What the code belongs to.
    enum Found { case jamiya(Jamiya), lammah(Lammah) }
    @State private var found: Found?
    @State private var isWorking = false
    @State private var sendError: String?
    @State private var showAgreement = false
    @FocusState private var codeFocused: Bool

    private var names: MemberNames { MemberNames.shared }
    private var service: JamiyaService? {
        session.currentUser.map { JamiyaService(store: session.store, me: $0) }
    }
    private var lammahService: LammahService? {
        session.currentUser.map { LammahService(store: session.store, me: $0) }
    }

    var body: some View {
        // One full-height sheet for every step: it slides up once and stays put, so the
        // keyboard never pushes it around (the small box used to jump up and resize).
        fullFlow
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        .sheet(isPresented: $showAgreement) {
            JamiyaTermsSheet(purpose: .join) { Task { await sendRequest() } }
        }
    }

    // MARK: - Full height: code, preview and "you're in" (Lammah)

    private var fullFlow: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    switch stage {
                    case .enterCode: enterCode
                    case .preview:
                        switch found {
                        case .jamiya(let jamiya): preview(jamiya)
                        case .lammah(let lammah): preview(lammah)
                        case nil: EmptyView()
                        }
                    case .sent: sentView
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
            Text("Ask the host for their code. It works for a Jam'iya or a Lammah.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            TextField("", text: $code)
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
        }
        .onAppear { codeFocused = true }
    }

    private func preview(_ jamiya: Jamiya) -> some View {
        let hostName = names.name(jamiya.hostId)
        let myId = session.currentUser?.id
        let alreadyIn = myId.map { jamiya.memberIds.contains($0) } ?? false

        return VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    AvatarView(initials: hostName.initials)
                    Text("Hosted by \(hostName)").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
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
                NoticeCard(icon: .info, title: "You'll join straight away", tone: .info)
            }
            if let sendError {
                Text(sendError).benahFont(.caption).foregroundStyle(Color.benah.danger)
            }
        }
    }

    // MARK: - Lammah: you're in

    private var sentView: some View {
        VStack(spacing: Space.s16) {
            BenahIconView(.check, size: 36)
                .foregroundStyle(Color.benah.success)
                .frame(width: 80, height: 80)
                .background(Color.benah.successTint, in: Circle())
                .padding(.top, Space.s32)
            Text("You're in")
                .benahFont(.title1)
                .foregroundStyle(Color.benah.textPrimary)
            Text(sentMessage)
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var sentMessage: String {
        guard case .lammah(let lammah) = found else { return "" }
        return "You've joined \(lammah.title). Open it to see the plan."
    }

    // MARK: - Lammah preview

    private func preview(_ lammah: Lammah) -> some View {
        let hostName = names.name(lammah.hostId)
        let myId = session.currentUser?.id
        let alreadyIn = myId.map { lammah.participantIds.contains($0) && !lammah.invitedIds.contains($0) } ?? false

        return VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    AvatarView(initials: hostName.initials)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hosted by \(hostName)").benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                        Text("Code \(lammah.joinCode)").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                }
                Text(lammah.title).benahFont(.title1).foregroundStyle(Color.benah.lammah)
                if !lammah.description.isEmpty {
                    Text(lammah.description).benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
                }
            }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.benah.lammahTint, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            VStack(spacing: Space.s12) {
                InfoRow(label: "People in", value: "\(lammah.memberIds.count)")
                InfoRow(label: "Date", value: lammah.confirmedWhenText ?? "Not picked yet")
                InfoRow(label: "Place", value: lammah.confirmedVenue?.name ?? "Not picked yet")
            }
            .benahCard()

            if alreadyIn {
                NoticeCard(icon: .info, title: "You're already in \(lammah.title)", tone: .info)
            } else if lammah.stage == .completed {
                NoticeCard(icon: .alert, title: "This Lammah has already happened", tone: .warning)
            } else {
                NoticeCard(icon: .info, title: "You'll join straight away",
                           message: "Then share the days you're free and vote.", tone: .info)
            }
            if let sendError {
                Text(sendError).benahFont(.caption).foregroundStyle(Color.benah.danger)
            }
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        BottomActionBar {
            switch stage {
            case .enterCode:
                Button {
                    Task { await findJamiya() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Find") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
            case .preview:
                if alreadyIn {
                    Button("Open") { openFound() }
                        .buttonStyle(.benah(.primary))
                } else {
                    Button {
                        // The rules are accepted once per account. Lammah has none.
                        if case .jamiya = found, !session.hasAcceptedTerms { showAgreement = true }
                        else { Task { await sendRequest() } }
                    } label: {
                        if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Join") }
                    }
                    .buttonStyle(.benah(.primary))
                    .disabled(isWorking || !canJoin)
                }
            case .sent:
                Button("Open") { openFound() }
                    .buttonStyle(.benah(.primary))
            }
        }
    }

    private var canJoin: Bool {
        guard let myId = session.currentUser?.id else { return false }
        switch found {
        case .jamiya(let jamiya):
            return jamiya.status == .waiting && !jamiya.isFull && !jamiya.memberIds.contains(myId)
        case .lammah(let lammah):
            return lammah.stage != .completed && !alreadyIn
        case nil:
            return false
        }
    }

    private var alreadyIn: Bool {
        guard let myId = session.currentUser?.id else { return false }
        switch found {
        case .jamiya(let jamiya): return jamiya.memberIds.contains(myId)
        case .lammah(let lammah): return lammah.participantIds.contains(myId) && !lammah.invitedIds.contains(myId)
        case nil: return false
        }
    }

    /// Closes the sheet and opens the group in its own tab (same path as a tapped notification).
    private func openFound() {
        let router = NotificationRouter.shared
        dismiss()
        switch found {
        case .jamiya(let jamiya): router.pendingJamiyaId = jamiya.id
        case .lammah(let lammah): router.pendingLammahId = lammah.id
        case nil: break
        }
    }

    // MARK: - Actions

    private func findJamiya() async {
        guard let service, let lammahService else { return }
        guard !JamiyaService.normalised(code).isEmpty else {
            codeError = "Enter the code the host shared"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            // The code itself says which module it belongs to.
            if let jamiya = try await service.find(code: code) {
                await names.load([jamiya.hostId], from: session.store)
                show(.jamiya(jamiya))
            } else if let lammah = try await lammahService.find(code: code) {
                await names.load([lammah.hostId], from: session.store)
                show(.lammah(lammah))
            } else {
                codeError = "No group found with this code."
            }
        } catch {
            codeError = "Couldn't check the code."
        }
    }

    private func show(_ group: Found) {
        found = group
        codeError = nil
        sendError = nil
        stage = .preview
    }

    private func sendRequest() async {
        guard !isWorking, let found else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch found {
            case .jamiya(let jamiya):
                guard let service else { return }
                try await service.joinWithCode(jamiya.id)
            case .lammah(let lammah):
                guard let lammahService else { return }
                try await lammahService.joinWithCode(lammah.id)
            }
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            switch found {
            case .jamiya(let jamiya):
                toasts.show("You've joined \(jamiya.name).", tone: .success, reduceMotion: reduceMotion)
                openFound()
            case .lammah:
                stage = .sent
            }
        } catch {
            sendError = error.localizedDescription
        }
    }
}
