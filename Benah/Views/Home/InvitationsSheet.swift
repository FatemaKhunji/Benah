// InvitationsSheet.swift
// The envelope button (Home and the Jam'iya tab) and the sheet it opens: every
// invitation waiting for an answer, each with Decline and Accept.
// Home shows Jam'iya and Lammah invitations; the Jam'iya tab only Jam'iya ones.

import SwiftUI

// MARK: - Envelope button

/// SF Symbol envelope with a red count badge when invitations are waiting.
/// `.tinted`: blue round tile beside the + (Jam'iya tab). `.plain`: exactly like the bell (Home).
struct InvitationsButton: View {
    enum Style { case tinted, plain }

    let count: Int
    var style: Style = .tinted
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
                .foregroundStyle(Color.benah.brandNavy)
                .frame(width: 36, height: 36)
                .background(Color.benah.brandNavyTint, in: Circle())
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
    let hostName: (String) -> String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s12) {
                    if jamiyas.isEmpty && lammahs.isEmpty {
                        VStack(spacing: Space.s8) {
                            Image(systemName: "envelope.open")
                                .font(.system(size: 32))
                                .foregroundStyle(Color.benah.textTertiary)
                            Text("No invitations right now")
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("When someone invites you, it shows up here.")
                                .benahFont(.bodyM)
                                .foregroundStyle(Color.benah.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, Space.s32)
                    }
                    ForEach(jamiyas) { jamiya in
                        JamiyaInvitationCard(jamiya: jamiya, hostName: hostName(jamiya.hostId))
                    }
                    ForEach(lammahs) { lammah in
                        LammahInvitationCard(lammah: lammah, hostName: hostName(lammah.hostId))
                    }
                }
                .padding(Space.s20)
            }
            .benahScreenBackground()
            .navigationTitle("Invitations")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Cards

/// Icon tile, name, one detail line, a badge, then Decline · Accept.
private struct InvitationCardLayout: View {
    let module: Module
    let title: String
    let detail: String
    /// What it is about, in the host's words (Lammah). Empty = not shown.
    var about = ""
    let busy: Bool
    let onDecline: () -> Void
    let onAccept: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                ModuleIconTile(module: module)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .benahFont(.title3)
                        .foregroundStyle(Color.benah.textPrimary)
                    Text(detail)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Spacer(minLength: Space.s8)
                StatusBadge(module.displayName, tone: module.badgeTone)
            }
            if !about.isEmpty {
                Text(about)
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.s8) {
                Button("Decline", action: onDecline)
                    .buttonStyle(.benah(.secondary))
                Button("Accept", action: onAccept)
                    .buttonStyle(.benah(.primary))
                    .needsConnection()
            }
            .disabled(busy)
        }
        .benahCard()
    }
}

private struct JamiyaInvitationCard: View {
    let jamiya: Jamiya
    let hostName: String

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false
    @State private var confirmDecline = false
    @State private var showAgreement = false

    var body: some View {
        InvitationCardLayout(module: .jamiya, title: jamiya.name,
                             detail: "\(jamiya.monthlyContribution.formatted()) a month · hosted by \(hostName)",
                             busy: busy,
                             onDecline: { confirmDecline = true },
                             onAccept: {
                                 // Terms are agreed once per account (create or join).
                                 if session.hasAcceptedTerms { Task { await accept() } } else { showAgreement = true }
                             })
            .sheet(isPresented: $showAgreement) {
                JamiyaTermsSheet(purpose: .join) { Task { await accept() } }
            }
            .alert("Decline the invitation?", isPresented: $confirmDecline) {
                Button("Decline", role: .destructive) { Task { await decline() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(hostName) will be notified.")
            }
    }

    private func accept() async {
        guard let me = session.currentUser else { return }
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

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var busy = false
    @State private var confirmDecline = false

    var body: some View {
        InvitationCardLayout(module: .lammah, title: lammah.title,
                             detail: ([lammah.dateRangeText].compactMap { $0 } + ["hosted by \(hostName)"])
                                 .joined(separator: " · "),
                             about: lammah.description,
                             busy: busy,
                             onDecline: { confirmDecline = true },
                             onAccept: { Task { await accept() } })
            .alert("Decline the invitation?", isPresented: $confirmDecline) {
                Button("Decline", role: .destructive) { Task { await decline() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(hostName) will be notified.")
            }
    }

    private func accept() async {
        guard let me = session.currentUser else { return }
        busy = true
        defer { busy = false }
        do {
            try await LammahService(store: session.store, me: me).acceptInvitation(lammah.id)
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

// MARK: - Module colours

/// The module's icon in its own colour on its tint (purple, red, teal).
struct ModuleIconTile: View {
    let module: Module
    var size: CGFloat = 40

    var body: some View {
        BenahIconView(module.icon, size: size * 0.5)
            .foregroundStyle(module.color)
            .frame(width: size, height: size)
            .background(module.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
