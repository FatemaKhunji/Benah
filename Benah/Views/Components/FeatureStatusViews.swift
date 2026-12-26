// FeatureStatusViews.swift
// Task X5 (Sarah Aljannusani): what members see of the admin's Manage tab.
//
//   FeatureFlags      · listens to appConfig/features once, for the whole app
//   PausedBanner      · on a tab whose feature an admin paused: why, and that groups are safe
//   AnnouncementBanner· the admin's announcement at the top of Home (members can hide it)
//
// The rules refuse creating or joining in a paused feature too, so this is only the
// friendly explanation, not the lock.

import SwiftUI
import Observation

@Observable @MainActor
final class FeatureFlags {
    static let shared = FeatureFlags()
    private(set) var status = FeatureStatus()
    /// The newest announcement an admin hasn't ended (nil: none).
    private(set) var announcement: Announcement?
    private var listening: Task<Void, Never>?
    private var listeningAnnouncements: Task<Void, Never>?

    func isPaused(_ module: Module) -> Bool { status.isPaused(module) }

    /// Starts listening (once), from MainTabView when a member signs in.
    ///
    /// 📘 Learning note: this can't be a `.task` on the banners themselves. A banner that
    /// shows nothing is an empty view, and SwiftUI never runs `.task` on an empty view, so
    /// it would never start listening and never appear.
    func start(store: DataStore) {
        if listeningAnnouncements == nil {
            listeningAnnouncements = Task { [weak self] in
                do {
                    for try await items in store.listen(Announcement.self, in: FirestorePath.announcements) {
                        self?.announcement = items.filter { $0.isShowing() }.max { $0.createdAt < $1.createdAt }
                    }
                } catch {
                    self?.listeningAnnouncements = nil
                }
            }
        }
        guard listening == nil else { return }
        listening = Task { [weak self] in
            do {
                for try await saved in store.listen(FeatureStatus.self, at: FirestorePath.featureStatus) {
                    self?.status = saved ?? FeatureStatus()
                }
            } catch {
                self?.listening = nil   // try again next time a tab opens
            }
        }
    }
}

struct PausedBanner: View {
    let module: Module
    @Environment(AppSession.self) private var session
    private var flags: FeatureFlags { FeatureFlags.shared }

    var body: some View {
        Group {
            if flags.isPaused(module) {
                HStack(alignment: .top, spacing: Space.s12) {
                    BenahIconView(.alert, size: 18)
                        .foregroundStyle(Color.benah.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(module.displayName) is paused for now")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(flags.status.message ?? "We're fixing a problem. Your groups and payments are safe; creating and joining are off for a short while.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(Space.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.benah.warningTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// How an announcement looks (also the preview in the admin's sheet).
struct AnnouncementCard: View {
    let title: String
    let message: String
    var onHide: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(.bell, size: 18)
                .foregroundStyle(Color.benah.brandNavy)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if !message.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(message)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Text("From Benah")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textTertiary)
            }
            Spacer(minLength: 0)
            if let onHide {
                Button(action: onHide) {
                    BenahIconView(.close, size: 14).foregroundStyle(Color.benah.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide announcement")
            }
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.benah.brandNavyTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The newest active announcement, until the admin ends it or this member hides it.
struct AnnouncementBanner: View {
    /// Ids this phone has hidden ("a,b,c").
    @AppStorage("hiddenAnnouncements") private var hidden = ""

    var body: some View {
        if let announcement = FeatureFlags.shared.announcement, announcement.isShowing(),
           !hidden.split(separator: ",").contains(Substring(announcement.id)) {
            AnnouncementCard(title: announcement.title, message: announcement.body) {
                hidden = (hidden.isEmpty ? "" : hidden + ",") + announcement.id
            }
        }
    }
}
