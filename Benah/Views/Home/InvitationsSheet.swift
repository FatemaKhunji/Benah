// InvitationsSheet.swift
// The envelope button (Home and the Jam'iya tab) and the sheet it opens: every
// invitation waiting for an answer, each with Decline and Accept.
// Home shows all of them; the Jam'iya, Lammah and Qattah tabs only their own.

import SwiftUI

// MARK: - Envelope button

/// SF Symbol envelope with a red count badge when invitations are waiting.
/// `.tinted`: blue round tile beside the + (Jam'iya tab). `.plain`: exactly like the bell (Home).
struct InvitationsButton: View {
    enum Style { case tinted, plain }

    let count: Int
    var style: Style = .tinted
    /// The Jam'iya tab uses its own purple.
    var tint = Color.benah.brandNavy
    var fill = Color.benah.brandNavyTint
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if style == .plain { plainLabel } else { tintedLabel }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count == 0 ? "Invitations" : "Invitations, \(count) waiting")
    }

    /// Same size, grey circle, outline glyph and badge as NotificationBell.
    private var plainLabel: some View {
        Image(systemName: "envelope")
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(Color.benah.textPrimary)
            .frame(width: 44, height: 44)
            .background(Color.benah.bgSurface, in: Circle())
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(count > 9 ? "9+" : "\(count)")
                        .benahFont(.labelS)
                        .foregroundStyle(Color.benah.textOnBrand)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(Color.benah.danger, in: Capsule())
                        .offset(x: 4, y: -4)
                }
            }
    }

    private var tintedLabel: some View {
            Image(systemName: count == 0 ? "envelope.open" : "envelope.open.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(fill, in: Circle())
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 18, minHeight: 18)
                            .padding(.horizontal, count > 9 ? 3 : 0)
                            .background(Color.benah.danger, in: Capsule())
                            .offset(x: 5, y: -5)
                    }
                }
                .frame(width: 44, height: 44) // bigger tap area
                .contentShape(Rectangle())
    }
}

// MARK: - Sheet

struct InvitationsSheet: View {
    var jamiyas: [Jamiya] = []
    var lammahs: [Lammah] = []
    /// Collections only: splits add people straight away.
    var qattahs: [Qattah] = []
    /// A Lammah card was tapped. The screen behind closes this sheet and opens the details
    /// as a full page, so joining never leaves the Lammah inside a pop-up.
    var onOpenLammah: (String) -> Void = { _ in }
    let hostName: (String) -> String

    /// Title bar plus the cards, so the sheet is only as tall as it needs to be.
    @State private var fittedHeight: CGFloat = 320
    /// The Jam'iya or Qattah whose card was tapped. It opens once this sheet has closed.
    @State private var toOpen: String?
    @State private var toOpenQattah: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s12) {
                    if jamiyas.isEmpty && lammahs.isEmpty && qattahs.isEmpty {
                        VStack(spacing: Space.s8) {
                            Image(systemName: "envelope.open")
                                .font(.system(size: 32))
                                .foregroundStyle(Color.benah.textTertiary)
                            Text("No invitations right now")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, Space.s32)
                    }
                    ForEach(jamiyas) { jamiya in
                        JamiyaInvitationCard(jamiya: jamiya, hostName: hostName(jamiya.hostId)) {
                            toOpen = jamiya.id
                            dismiss()
                        }
                    }
                    ForEach(lammahs) { lammah in
                        LammahInvitationCard(lammah: lammah, hostName: hostName(lammah.hostId)) {
                            onOpenLammah(lammah.id)
                        }
                    }
                    ForEach(qattahs) { qattah in
                        QattahInvitationCard(qattah: qattah, hostName: hostName(qattah.hostId)) {
                            toOpenQattah = qattah.id
                            dismiss()
                        }
                    }
                }
                .padding(Space.s20)
            }
            // Scrolls only when there are more invitations than fit on the screen.
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentSize.height + $0.contentInsets.top
            } action: { _, height in
                if height > 0 { fittedHeight = height }
            }
            .benahScreenBackground()
            .navigationTitle("Invitations")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.height(fittedHeight)])
        .presentationDragIndicator(.visible)
        // Same path as a tapped notification: its own tab opens it, also from Home.
        .onDisappear {
            if let toOpen { NotificationRouter.shared.pendingJamiyaId = toOpen }
            if let toOpenQattah { NotificationRouter.shared.pendingQattahId = toOpenQattah }
        }
    }
}

// MARK: - Cards

/// Icon tile, name, the detail lines, then Decline · Accept.
struct InvitationCardLayout: View {
    let module: Module
    let title: String
    let details: [String]
    let busy: Bool
    /// Opens the invitation's own page. Nil = the card doesn't open.
    var onOpen: (() -> Void)?
    let onDecline: () -> Void
    let onAccept: () -> Void
    @Environment(AppSession.self) private var session

    var body: some View {
        if let onOpen {
            card.contentShape(Rectangle()).onTapGesture { if !busy { onOpen() } }
        } else {
            card
        }
    }

    @ViewBuilder private var top: some View {
        if let onOpen {
            Button(action: onOpen) {
                HStack(spacing: Space.s8) {
                    summary
                    BenahIconView(.chevron, size: 13)
                        .foregroundStyle(Color.benah.textTertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityHint("Opens the invitation")
        } else {
            summary
        }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            ModuleIconTile(module: module)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(module.displayName)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.title3)
                    .foregroundStyle(Color.benah.textPrimary)
                ForEach(details, id: \.self) { line in
                    Text(line)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            top
            HStack(spacing: Space.s8) {
                Button("Decline", action: onDecline)
                    .buttonStyle(.benah(.destructive))
                Button("Accept", action: onAccept)
                    .buttonStyle(.benah(.primary))
                    .needsConnection()
                    // A restricted account can't join new groups (task X3); declining still works.
                    .disabled(session.isLimited)
            }
            .disabled(busy)
            // A tap on a dimmed button doesn't open the card behind it.
            .contentShape(Rectangle())
            .onTapGesture {}
            if session.isLimited {
                Text("Your account is restricted, so you can't accept invitations for now.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            }
        }
        .benahCard()
    }
}

private struct JamiyaInvitationCard: View {
    let jamiya: Jamiya
    let hostName: String
    let onOpen: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false
    @State private var confirmDecline = false
    @State private var showAgreement = false

    var body: some View {
        InvitationCardLayout(module: .jamiya, title: jamiya.name,
                             details: ["\(jamiya.monthlyContribution.formatted()) a month", "Hosted by \(hostName)"],
                             busy: busy,
                             onOpen: onOpen,
                             onDecline: { confirmDecline = true },
                             onAccept: {
                                 // Paused for me? Say so now, not after the rule pages.
                                 if let paused = FeatureFlags.shared.pausedMessage(.jamiya, .join) {
                                     toasts.show(paused, tone: .danger, reduceMotion: reduceMotion)
                                     return
                                 }
                                 // The rules are accepted once per account.
                                 if session.hasAcceptedTerms(for: .jamiya) { Task { await accept() } } else { showAgreement = true }
                             })
            .sheet(isPresented: $showAgreement) {
                GroupTermsSheet(module: .jamiya, purpose: .join) { Task { await accept() } }
            }
            .alert("Decline the invitation?", isPresented: $confirmDecline) {
                Button("Decline", role: .destructive) { Task { await decline() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(hostName) will be notified.")
            }
    }

    private func accept() async {
        guard !busy, let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await JamiyaService(store: session.store, me: me).acceptInvitation(jamiya.id)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            toasts.show("You've joined \(jamiya.name). Choose your turn when you're ready.",
                        tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func decline() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await JamiyaService(store: session.store, me: me).declineInvitation(jamiya.id)
            toasts.show("Invitation declined", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

private struct LammahInvitationCard: View {
    let lammah: Lammah
    let hostName: String
    let onOpen: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false
    @State private var confirmDecline = false
    @State private var showAgreement = false

    var body: some View {
        InvitationCardLayout(module: .lammah, title: lammah.title,
                             details: [lammah.dateRangeText, "Hosted by \(hostName)"].compactMap { $0 },
                             busy: busy,
                             onOpen: onOpen,
                             onDecline: { confirmDecline = true },
                             onAccept: {
                                 // Paused for me? Say so now, not after the rule pages.
                                 if let paused = FeatureFlags.shared.pausedMessage(.lammah, .join) {
                                     toasts.show(paused, tone: .danger, reduceMotion: reduceMotion)
                                     return
                                 }
                                 // The rules are accepted once per account.
                                 if session.hasAcceptedTerms(for: .lammah) { Task { await accept() } } else { showAgreement = true }
                             })
            .sheet(isPresented: $showAgreement) {
                GroupTermsSheet(module: .lammah, purpose: .join) { Task { await accept() } }
            }
            .alert("Decline the invitation?", isPresented: $confirmDecline) {
                Button("Decline", role: .destructive) { Task { await decline() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(hostName) will be notified.")
            }
    }

    private func accept() async {
        guard !busy, let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).acceptInvitation(lammah.id)
            Task { await askForNotificationsAtMeaningfulMoment(session) }
            toasts.show("You've joined \(lammah.title).", tone: .success, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func decline() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).declineInvitation(lammah.id)
            toasts.show("Invitation declined", tone: .info, reduceMotion: reduceMotion)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }
}

// MARK: - Opened invitation

/// One invitation on its own screen (a Jam'iya's opens its own page instead): who it is from,
/// what it is about, then Accept and Decline at the bottom.
struct InvitationDetailLayout: View {
    struct Row { let icon: BenahIcon; let text: String }

    let module: Module
    let title: String
    let hostName: String
    let description: String
    let rows: [Row]
    let busy: Bool
    let onDecline: () -> Void
    let onAccept: () -> Void

    @State private var confirmDecline = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                InvitationHeading(module: module, overline: "You're invited", title: title, hostName: hostName)
                if !description.isEmpty {
                    Text(description)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                VStack(alignment: .leading, spacing: Space.s12) {
                    ForEach(rows, id: \.text) { row in
                        HStack(alignment: .top, spacing: Space.s12) {
                            BenahIconView(row.icon, size: 18)
                                .foregroundStyle(module.color)
                                .frame(width: 24)
                            Text(row.text)
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textPrimary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .benahCard()
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .safeAreaInset(edge: .bottom) {
            InvitationAnswerBar(busy: busy, onDecline: { confirmDecline = true }, onAccept: onAccept)
        }
        .alert("Decline the invitation?", isPresented: $confirmDecline) {
            Button("Decline", role: .destructive, action: onDecline)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(hostName) will be notified.")
        }
    }
}

/// The top of an invitation, and of a group found by its code: the same in the three modules, only
/// the icon and the colour differ.
struct InvitationHeading: View {
    let module: Module
    /// "You're invited", or "Code 123456".
    let overline: String
    let title: String
    let hostName: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            ModuleIconTile(module: module, size: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(overline)
                    .benahFont(.overline)
                    .foregroundStyle(module.color)
                Text(title)
                    .benahFont(.title1)
                    .foregroundStyle(Color.benah.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Hosted by \(hostName)")
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Decline · Accept at the bottom of an opened invitation, in the same order as on the card.
struct InvitationAnswerBar: View {
    /// What happens after accepting, when it's worth saying.
    var note: String? = nil
    let busy: Bool
    /// Off when nobody new can join any more. `note` then says why.
    var canAccept = true
    let onDecline: () -> Void
    let onAccept: () -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BottomActionBar {
            if session.isLimited {
                Text("Your account is restricted, so you can't accept invitations for now.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.danger)
            } else if let note {
                Text(note)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            if !canAccept {
                declineButton
            } else if typeSize.isAccessibilitySize {
                acceptButton
                declineButton
            } else {
                HStack(spacing: Space.s8) {
                    declineButton.frame(width: 120)
                    acceptButton
                }
            }
        }
        .multilineTextAlignment(.center)
    }

    private var declineButton: some View {
        Button("Decline", action: onDecline)
            .buttonStyle(.benah(.destructive))
            .disabled(busy)
    }

    private var acceptButton: some View {
        Button("Accept", action: onAccept)
            .buttonStyle(.benah(.primary))
            .needsConnection()
            .disabled(busy || session.isLimited)
    }
}

// MARK: - Module colours

/// The module's icon in its own colour on its tint (purple, red, teal).
struct ModuleIconTile: View {
    let module: Module
    var size: CGFloat = 40

    var body: some View {
        BenahIconView(module.icon, size: size * 0.5)
            .foregroundStyle(module.homeText)
            .frame(width: size, height: size)
            .background(module.homeTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
