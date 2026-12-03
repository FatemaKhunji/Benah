// LammahHomeView.swift
// The Lammah tab: "Plan Lammahs together" with Invitations, Planning, Upcoming and
// Completed (Figma: LammahHome-* and LammahHome-NewAccountEmpty), plus
// "Join with a code" (JoinLammahWithCode).

import SwiftUI
import Observation

// MARK: - Navigation

/// Every screen you can push inside the Lammah tab.
enum LammahRoute: Hashable {
    /// The main screen of a Lammah; what it shows depends on its stage.
    case lammah(String)
    case participants(String)
    case placeDetails(lammahId: String, venueId: String)
    case placeForm(lammahId: String, suggest: Bool)
    case attendance(String)
    case costs(String)
    case costBreakdown(String)
    case pickNewDates(String)
    case voteResults(String)
    /// Change your days/times while others are still adding theirs.
    case myDays(String)
    /// Change your date vote.
    case vote(String)
}

@Observable
@MainActor
final class LammahNavigator {
    var path: [LammahRoute] = []

    func push(_ route: LammahRoute) { path.append(route) }
    func pop() { if !path.isEmpty { path.removeLast() } }
    func popToRoot() { path.removeAll() }
}

/// The whole Lammah tab: its own navigation stack and the shared live feed.
struct LammahTab: View {
    @Environment(AppSession.self) private var session
    @State private var feed = LammahFeed()
    @State private var navigator = LammahNavigator()

    var body: some View {
        NavigationStack(path: $navigator.path) {
            LammahHomeView()
                .navigationDestination(for: LammahRoute.self) { route in
                    LammahDestination(route: route)
                }
        }
        .environment(feed)
        .environment(navigator)
        .task(id: session.userId) { await feed.start(session: session) }
    }
}

struct LammahDestination: View {
    let route: LammahRoute
    @Environment(LammahFeed.self) private var feed

    var body: some View {
        switch route {
        case .lammah(let id): live(id) { LammahStageView(lammah: $0) }
        case .participants(let id): live(id) { ParticipantsView(lammah: $0) }
        case .placeDetails(let id, let venueId): live(id) { PlaceDetailsView(lammah: $0, venueId: venueId) }
        case .placeForm(let id, let suggest): live(id) { PlaceFormView(lammah: $0, mode: suggest ? .suggest : .add) }
        case .attendance(let id): live(id) { AttendanceView(lammah: $0) }
        case .costs(let id): live(id) { LammahCostsView(lammah: $0) }
        case .costBreakdown(let id): live(id) { CostBreakdownView(lammah: $0) }
        case .pickNewDates(let id): live(id) { PickNewDatesView(lammah: $0) }
        case .voteResults(let id): live(id) { VoteResultsView(lammah: $0) }
        case .myDays(let id): live(id) { MemberAvailabilityView(lammah: $0, isPushed: true) }
        case .vote(let id): live(id) { VoteOnDateView(lammah: $0, isPushed: true) }
        }
    }

    @ViewBuilder
    private func live<V: View>(_ id: String, @ViewBuilder _ screen: (Lammah) -> V) -> some View {
        if let lammah = feed.lammah(id) {
            screen(lammah)
        } else {
            LammahScreen(title: "Lammah") {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
    }
}

// MARK: - Home

struct LammahHomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(LammahFeed.self) private var feed
    @Environment(LammahNavigator.self) private var navigator
    @Environment(ToastCenter.self) private var toasts
    @Environment(TabBarChrome.self) private var chrome: TabBarChrome?

    @State private var showCreate = false
    @State private var showJoin = false

    private var uid: String { session.userId ?? "" }

    private var visible: [Lammah] {
        feed.lammahs.filter { $0.status(of: uid) != .declined }
    }

    private var invitations: [Lammah] { visible.filter { $0.status(of: uid) == .invited } }
    private var joined: [Lammah] { visible.filter { $0.status(of: uid) == .joined } }
    private var planning: [Lammah] { joined.filter { ![.confirmed, .completed].contains($0.stage) } }
    private var upcoming: [Lammah] {
        joined.filter { $0.stage == .confirmed }
            .sorted { ($0.confirmedOption?.day ?? "") < ($1.confirmedOption?.day ?? "") }
    }
    private var completed: [Lammah] { joined.filter { $0.stage == .completed } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                VStack(alignment: .leading, spacing: 2) {
                    OverlineLabel("Plan Lammahs together", color: Color.benah.lammah)
                    Text("Lammah").benahFont(.title1).foregroundStyle(Color.benah.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.top, Space.s16)

                if !feed.isLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if visible.isEmpty {
                    emptyState
                } else {
                    HStack(spacing: Space.s12) {
                        Button("Create Lammah") { showCreate = true }
                            .buttonStyle(.benah(.primary))
                            .disabled(session.currentUser?.isLimited == true)
                        Button("Join with code") { showJoin = true }
                            .buttonStyle(.benah(.secondary))
                    }

                    if !invitations.isEmpty {
                        section("Invitations") {
                            ForEach(invitations) { InvitationCard(lammah: $0, accept: accept, decline: decline) }
                        }
                    }
                    if !planning.isEmpty {
                        section("Planning") { ForEach(planning) { row($0) } }
                    }
                    if !upcoming.isEmpty {
                        section("Upcoming") { ForEach(upcoming) { row($0) } }
                    }
                    if !completed.isEmpty {
                        section("Completed") { ForEach(completed) { row($0) } }
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, 120) // room for the floating tab bar
        }
        .benahScreenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { chrome?.isHidden = false }
        .fullScreenCover(isPresented: $showCreate, onDismiss: {
            // The create screens hide the tab bar; bring it back if we're still on the list.
            if navigator.path.isEmpty { chrome?.isHidden = false }
        }) {
            CreateLammahFlow { newId in
                showCreate = false
                navigator.push(.lammah(newId))
            }
            .environment(feed)
            .toastHost()
        }
        .sheet(isPresented: $showJoin) {
            JoinWithCodeSheet { lammah in
                showJoin = false
                navigator.push(.lammah(lammah.id))
            }
            .environment(feed)
        }
    }

    private var emptyState: some View {
        VStack(spacing: Space.s16) {
            ZStack {
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .fill(Color.benah.lammahTint)
                    .frame(width: 140, height: 140)
                Circle().fill(Color.benah.bgSurface).frame(width: 84, height: 84)
                BenahIconView(.lammah, size: 40).foregroundStyle(Color.benah.lammah)
            }
            .padding(.top, 48)
            Text("No Lammahs yet").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
            Text("Plan a get-together, find a date that suits everyone and share the costs fairly.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
                .multilineTextAlignment(.center)
            Button("Plan a Lammah") { showCreate = true }
                .buttonStyle(.benah(.primary))
                .disabled(session.currentUser?.isLimited == true)
            Button("Join with a code") { showJoin = true }
                .buttonStyle(.benah(.secondary))
        }
        .frame(maxWidth: .infinity)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            OverlineLabel(title)
            content()
        }
    }

    private func row(_ lammah: Lammah) -> some View {
        Button { navigator.push(.lammah(lammah.id)) } label: {
            LammahRow(lammah: lammah, status: LammahHomeStatus(lammah: lammah, uid: uid, feed: feed))
        }
        .buttonStyle(.plain)
    }

    private func accept(_ lammah: Lammah) {
        var copy = lammah
        copy.memberStatus[uid] = .joined
        Task { await feed.save(copy) }
        navigator.push(.lammah(lammah.id))
    }

    private func decline(_ lammah: Lammah) {
        var copy = lammah
        copy.memberStatus[uid] = .declined
        Task { await feed.save(copy) }
        toasts.show("Invitation declined")
    }
}

// MARK: - Rows

/// What a Lammah's row says for the signed-in user.
struct LammahHomeStatus {
    var subtitle: String
    var badge: String
    var tone: BadgeTone
    var progress: Double? = nil
    var caption: String? = nil
    var icon: BenahIcon = .lammah
    var muted = false

    @MainActor
    init(lammah l: Lammah, uid: String, feed: LammahFeed) {
        let isHost = l.isHost(uid)
        let people = l.activeIds.count
        let who: String = {
            let base = isHost ? "You organise · \(people) people" : "\(feed.name(l.hostId, markYou: false)) organises · \(people) people"
            if l.approach == .placeFirst, let place = l.venues.first?.name, l.stage != .confirmed {
                return "\(place) · " + (isHost ? "you organise · \(people) people" : base)
            }
            return base
        }()
        subtitle = who
        badge = ""
        tone = .lammah

        switch l.stage {
        case .collectingAvailability:
            let done = l.respondedIds.count, total = max(l.joinedIds.count, 1)
            progress = Double(done) / Double(total)
            if isHost {
                badge = "Collecting"; tone = .info
                caption = "\(done) of \(total) have added their days"
            } else if l.availability[uid] != nil {
                badge = "Waiting"; tone = .neutral
                caption = "You sent your days · \(done) of \(total) have added theirs"
            } else {
                badge = "Add your days"; tone = .lammah
                caption = "Pick your days, \(LammahDay.range(of: l.candidateDayKeys))"
            }
        case .needsDecision:
            let anyFull = !l.fullMatches(in: l.dateOptions).isEmpty
            if anyFull {
                badge = "Results ready"; tone = .success
                subtitle = who + " · all \(l.respondedIds.count) replied"
            } else {
                badge = "Needs decision"; tone = .warning
                subtitle = who + " · no common time yet"
            }
            icon = .calendar
        case .groupDecision:
            badge = "Asking group"; tone = .info
            let answered = l.groupQuestion?.answers.count ?? 0
            let asked = l.joinedIds.count - (l.groupQuestion?.excludedIds.count ?? 0)
            progress = asked > 0 ? Double(answered) / Double(asked) : 0
            caption = "\(answered) of \(asked) answered"
        case .dateVote:
            let votes = l.dateVotes.count, total = max(l.joinedIds.count, 1)
            progress = Double(votes) / Double(total)
            badge = (!isHost && l.dateVotes[uid] == nil) ? "Vote now" : "Voting"
            tone = .lammah
            var text = "Date vote open · \(votes) of \(total) voted"
            if let closes = l.voteClosesAt { text += " · closes \(LammahDay.short(LammahDay.key(closes)))" }
            caption = text
        case .choosingVenue:
            badge = isHost ? "Add places" : "Choosing place"; tone = .lammah
            progress = 0.75
            caption = "\(l.dateLine) confirmed · " + (isHost ? "add places for the group to vote on" : "places coming soon")
        case .venueVote:
            let votes = l.venueVotes.count, total = max(l.joinedIds.count, 1)
            progress = Double(votes) / Double(total)
            badge = (!isHost && l.venueVotes[uid] == nil) ? "Vote now" : "Voting"; tone = .lammah
            var text = "Venue vote open · \(votes) of \(total) voted"
            if let lead = l.leadingVenue { text += " · \(lead.name.split(separator: " ").first.map(String.init) ?? lead.name) leads" }
            caption = text
        case .finalCheck:
            badge = "Final check"; tone = .warning
            progress = 0.9
            caption = "\(l.dateLine) · \(l.placeName) · check attendance"
        case .confirmed:
            badge = "Confirmed"; tone = .success
            icon = .calendar
            if let option = l.confirmedOption {
                let start = LammahTime.clock(option.slot.resolvedParts.first?.hours.start ?? 8)
                let timeName = LammahTime.shortName(option.slot)
                subtitle = "\(LammahDay.short(option.day)) · \(timeName), \(start) · \(l.placeName)"
            }
        case .completed:
            badge = "Completed"; tone = .neutral
            icon = .calendar
            muted = true
            if let option = l.confirmedOption {
                let attended = l.goingIds.count + l.childrenGoing
                subtitle = "\(LammahDay.shortWithYear(LammahDay.date(option.day))) · \(attended) attended"
            }
        }
    }
}

struct LammahRow: View {
    let lammah: Lammah
    let status: LammahHomeStatus

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s12) {
                IconTile(icon: status.icon,
                         tint: status.muted ? Color.benah.bgSunken : Color.benah.lammahTint,
                         color: status.muted ? Color.benah.textSecondary : Color.benah.lammah)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lammah.title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text(status.subtitle)
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s8)
                StatusBadge(status.badge, tone: status.tone)
                BenahIconView(.chevron, size: 14).foregroundStyle(Color.benah.textSecondary)
            }
            if let progress = status.progress {
                VoteBar(fraction: progress)
            }
            if let caption = status.caption {
                Text(caption).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .benahCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the Lammah")
    }
}

struct InvitationCard: View {
    let lammah: Lammah
    let accept: (Lammah) -> Void
    let decline: (Lammah) -> Void
    @Environment(LammahFeed.self) private var feed

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .top, spacing: Space.s12) {
                AvatarView(initials: feed.initials(lammah.hostId), tone: .teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lammah.title).benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                    Text(line).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Space.s8) {
                Button { decline(lammah) } label: { Text("Decline").frame(maxWidth: .infinity) }
                    .buttonStyle(.benah(.secondary, size: .small))
                Button { accept(lammah) } label: { Text("Accept").frame(maxWidth: .infinity) }
                    .buttonStyle(.benah(.primary, size: .small))
            }
        }
        .benahCard()
    }

    private var line: String {
        var text = "From \(feed.name(lammah.hostId, markYou: false))"
        switch lammah.stage {
        case .collectingAvailability:
            text += " · pick your days, \(LammahDay.range(of: lammah.candidateDayKeys))"
        case .dateVote:
            text += " · date vote open"
        case .confirmed, .finalCheck:
            if let option = lammah.confirmedOption { text += " · \(LammahDay.short(option.day))" }
        default:
            break
        }
        return text
    }
}

// MARK: - Join with a code

struct JoinWithCodeSheet: View {
    let onJoined: (Lammah) -> Void

    @Environment(AppSession.self) private var session
    @Environment(LammahFeed.self) private var feed
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var error: String?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack {
                Text("Join with a code").benahFont(.title2).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    BenahIconView(.close, size: 18)
                        .foregroundStyle(Color.benah.textPrimary)
                        .frame(width: 44, height: 44)
                        .background(Color.benah.bgSunken, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            Text("Enter the code the organiser shared with you.")
                .benahFont(.bodyM)
                .foregroundStyle(Color.benah.textSecondary)
            BenahTextField(label: "Lammah code", text: $code, placeholder: "LMH-5T2C",
                           isRequired: true, error: error)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button(isWorking ? "Joining…" : "Join Lammah") { Task { await join() } }
                .buttonStyle(.benah(.primary))
                .disabled(code.trimmingCharacters(in: .whitespaces).count < 4 || isWorking)
        }
        .padding(Space.s20)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.xl)
    }

    private func join() async {
        guard let uid = session.userId else { return }
        isWorking = true
        defer { isWorking = false }
        guard var lammah = await feed.find(code: code) else {
            error = "We couldn't find a Lammah with that code"
            return
        }
        if lammah.status(of: uid) != .joined {
            if !lammah.participantIds.contains(uid) { lammah.participantIds.append(uid) }
            lammah.memberStatus[uid] = .joined
            lammah.memberSource[uid] = "Joined with a code"
            await feed.save(lammah)
        }
        onJoined(lammah)
    }
}
