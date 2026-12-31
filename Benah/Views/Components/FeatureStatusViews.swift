// FeatureStatusViews.swift
// Task X5 (Sarah Aljannusani): what members see of the admin's Manage tab.
//
//   FeatureFlags      · listens to appConfig/features once, for the whole app
//   PausedBanner      · on a tab whose feature an admin paused: why, and that groups are safe
//   AnnouncementBanner· the admin's announcements at the top of Home (members can hide
//                       them, except the ones the admin marked Important)
//
// The rules refuse creating or joining in a paused feature too, so this is only the
// friendly explanation, not the lock.

import SwiftUI
import Observation

@Observable @MainActor
final class FeatureFlags {
    static let shared = FeatureFlags()
    private(set) var status = FeatureStatus()
    /// Every announcement; `Announcement.forHome` picks the ones to show.
    private(set) var announcements: [Announcement] = []
    private var listening: Task<Void, Never>?
    private var listeningAnnouncements: Task<Void, Never>?
    private var waitingForEnd: Task<Void, Never>?

    /// When this member's account was made (a security pause only stops new accounts).
    var accountCreatedAt: Date?

    /// Both creating and joining are stopped for me (the + button and empty-state buttons).
    func isPaused(_ module: Module) -> Bool {
        blocks(module, .create) && blocks(module, .join)
    }

    /// One action stopped for me right now (it ends by itself at its time).
    func blocks(_ module: Module, _ action: PauseAction) -> Bool {
        status.blocks(module, action, accountCreatedAt: accountCreatedAt)
    }

    /// Why this is stopped for me right now, to show before the rule pages. nil = it isn't.
    func pausedMessage(_ module: Module, _ action: PauseAction) -> String? {
        blocks(module, action) ? PauseCheck.message(status.pause(module), module: module, action: action) : nil
    }

    /// Something in this feature is stopped for me.
    func anyBlocked(_ module: Module) -> Bool { blocks(module, .create) || blocks(module, .join) }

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
                        self?.announcements = items
                        self?.waitForNextEnd()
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
                    self?.waitForNextEnd()
                }
            } catch {
                self?.listening = nil   // try again next time a tab opens
            }
        }
    }

    /// The next pause or announcement to end by itself (nil: none has an end time ahead).
    nonisolated static func nextEnd(_ status: FeatureStatus, _ announcements: [Announcement], now: Date = .now) -> Date? {
        let ends = Module.allCases.compactMap { module in
            status.pause(module).flatMap { $0.isActive(at: now) ? $0.until : nil }
        } + announcements.filter { $0.isShowing(at: now) }.compactMap(\.endsAt)
        return ends.filter { $0 > now }.min()
    }

    /// Nothing is saved when an end time passes, so an open screen would keep the old box and
    /// grey buttons. This waits for that moment and tells the screens to look again.
    private func waitForNextEnd() {
        waitingForEnd?.cancel()
        guard let end = Self.nextEnd(status, announcements) else { return }
        waitingForEnd = Task { [weak self] in
            while end > .now {
                do { try await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.5)) } catch { return }
            }
            guard let self, !Task.isCancelled else { return }
            self.withMutation(keyPath: \.status) {}
            self.withMutation(keyPath: \.announcements) {}
            self.waitForNextEnd()
        }
    }
}

struct PausedBanner: View {
    let module: Module
    @Environment(AppSession.self) private var session
    private var flags: FeatureFlags { FeatureFlags.shared }
    private var pause: ModulePause? { flags.status.pause(module) }

    /// "Creating new Jam'iyas is paused until 6:00 PM".
    private var title: String {
        let create = flags.blocks(module, .create), join = flags.blocks(module, .join)
        let what = create && join ? "\(module.displayName) is paused"
            : create ? "Creating \(module.pluralName) is paused" : "Joining \(module.pluralName) is paused"
        return what + (pause?.until.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? " for now")
    }

    private var detail: String {
        let why = pause?.note ?? pause?.reason.defaultNote ?? flags.status.message ?? PauseReason.technical.defaultNote
        let newOnly = pause?.onlyNewAccounts == true ? " This is only for accounts newer than 7 days." : ""
        return "\(why)\(newOnly) Your groups and payments work as usual."
    }

    var body: some View {
        Group {
            if flags.anyBlocked(module) {
                HStack(alignment: .top, spacing: Space.s12) {
                    BenahIconView(.alert, size: 18)
                        .foregroundStyle(Color.benah.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        Text(detail)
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
    /// Important ones look different, so members see why there is no X.
    var isImportant = false
    var onHide: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            BenahIconView(isImportant ? .alert : .bell, size: 18)
                .foregroundStyle(isImportant ? Color.benah.warning : Color.benah.brandNavy)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                if !message.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(message)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                Text(isImportant ? "Important · From Benah" : "From Benah")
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
        .background(isImportant ? Color.benah.warningTint : Color.benah.brandNavyTint,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Important announcements until the admin ends them, and the newest ordinary one until
/// the admin ends it or this member hides it.
struct AnnouncementBanner: View {
    /// Ids this phone has hidden ("a,b,c").
    @AppStorage("hiddenAnnouncements") private var hidden = ""

    var body: some View {
        let hiddenIds = Set(hidden.split(separator: ",").map(String.init))
        ForEach(Announcement.forHome(FeatureFlags.shared.announcements, hidden: hiddenIds)) { item in
            if item.isImportant {
                AnnouncementCard(title: item.title, message: item.body, isImportant: true)
            } else {
                AnnouncementCard(title: item.title, message: item.body) {
                    hidden = (hidden.isEmpty ? "" : hidden + ",") + item.id
                }
            }
        }
    }
}
