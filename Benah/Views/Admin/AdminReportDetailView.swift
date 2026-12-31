// AdminReportDetailView.swift
// Task X2 (Sarah Aljannusani): one report.
//
//   What was reported · in which group (opens the group page) · by whom · when
//   Who it's about: picked from the group's members (the reporter doesn't name anyone)
//   The payment, if it was reported from one (ReportedPaymentSection)
//   Outcome: No action needed · Send a warning · Restrict the account (7 / 30 days / until lifted)
//   Note (optional) → Resolve: Face ID, then the people involved are told and it's logged.
//
// The reporter only hears that it was dealt with, never what happened to whom.

import SwiftUI

struct AdminReportDetailView: View {
    @State var report: Report

    @Environment(AppSession.self) private var session
    @State private var group: AdminGroup?
    /// The report names a group that doesn't exist any more (the host or an admin deleted it).
    @State private var groupGone = false
    /// True until the group and its members are read: grey shapes instead of the choices.
    @State private var isLoadingGroup = true
    /// The group's review, for "Put the group under review" on a report about the group.
    @State private var review: GroupReview?
    @State private var members: [AppUser] = []
    /// The person the report is about deleted their account (29 Dec, Sarah): it says so, and
    /// a warning or restriction can't be chosen.
    @State private var aboutGone = false
    @State private var aboutId: String?
    /// A report names one person: only they are listed, so others aren't shown next to a
    /// warning they had nothing to do with (29 Dec, Sarah). "Someone else" shows the rest.
    @State private var showsEveryone = false
    /// Nothing is chosen when the report opens: the admin picks one, then Resolve works.
    @State private var chosen: Report.Outcome?
    @State private var confirmCloseQuestion = false
    private var outcome: Report.Outcome { chosen ?? .noAction }
    @State private var length: RestrictionLength = .week
    @State private var note = ""
    @State private var confirm = false
    @State private var isWorking = false
    @State private var error: String?
    @State private var done: String?
    @State private var replyText = ""
    /// What the admin chose for the payment. Resolve report saves it, with the action below.
    @State private var decided: PaymentDecision?
    /// It's saved, but the report isn't closed yet: Resolve report only does the rest.
    @State private var isPaymentSaved = false
    /// Why Resolve report didn't work, next to its button (the top of the page may be out of sight).
    @State private var resolveError: String?

    private var isOpen: Bool { report.status == .open }
    private var person: AppUser? { members.first { $0.id == aboutId } }

    var body: some View {
        List {
            header
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            if let done {
                Label(done, systemImage: "checkmark.circle")
                    .foregroundStyle(Color.benah.success)
            }
            if report.isQuestion == true {
                questionSection
            } else if isOpen {
                decision
            } else {
                result
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .adminTabBarRoom()
        .tint(Color.benah.brandNavy)
        // Room under the round back button, so the top isn't hidden behind it (30 Dec, Sarah).
        .contentMargins(.top, Space.s16, for: .scrollContent)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadGroup() }
        // The member chose a ready reason: it's already in the note for a warning or restriction.
        .onChange(of: chosen) {
            if let decided {
                if chosen == .noAction { if note == decided.note { note = "" } }
                else if note.isEmpty, aboutId == decided.personId { note = decided.note }
            } else if chosen != nil, chosen != .noAction, note.isEmpty,
               (AdminNoteTemplates.forMember(reason: report.reason, module: report.module, byHost: true)
                + AdminNoteTemplates.behaviour).contains(report.details) {
                note = report.details
            }
        }
        // With a payment decision the note says what one of the two did: it doesn't fit the other.
        .onChange(of: aboutId) {
            guard let decided, outcome.needsPerson else { return }
            if aboutId == decided.personId, note.isEmpty { note = decided.note }
            if aboutId != decided.personId, note == decided.note { note = "" }
        }
        .alert(confirmTitle, isPresented: $confirm) {
            Button(outcome == .noAction ? "Resolve" : outcome == .warning ? "Send warning" : "Restrict",
                   role: outcome == .noAction ? nil : .destructive) {
                Task { await resolve() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    // MARK: What was reported

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    StatusBadge(isOpen ? "Open" : (report.isAsk ? "Answered" : "Resolved"), tone: isOpen ? .warning : .neutral)
                    if report.isAsk {
                        StatusBadge("Question", tone: .neutral, showsDot: false)
                    }
                    if report.isAppeal {
                        StatusBadge("Appeal", tone: .danger, showsDot: false)
                    }
                    if let module = report.module {
                        StatusBadge(module.displayName, tone: module.badgeTone, showsDot: false)
                    }
                }
                Text(report.reason)
                    .benahFont(.title2)
                    .foregroundStyle(Color.benah.textPrimary)
                if !report.details.isEmpty {
                    Text(report.details)
                        .benahFont(.bodyM)
                        .foregroundStyle(Color.benah.textPrimary)
                }
                // Who it's about and who sent it, clearly apart (29 Dec, Sarah).
                // A report says who it's about, with their picture (an appeal is about the
                // person who sent it, so it doesn't).
                if !report.isAsk, !report.isAppeal {
                    HStack(spacing: Space.s8) {
                        // Only a person gets a picture: the module badge and the group row
                        // below already show the group, so no second icon (31 Dec, Sarah).
                        if let name = report.aboutName {
                            AvatarView(initials: name.initials, size: .small)
                        }
                        Text(report.aboutName.map { "About \($0)" }
                             ?? (report.paymentId != nil ? "About a payment" : "About the group"))
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.textPrimary)
                        if aboutGone { StatusBadge("Deleted account", tone: .neutral) }
                    }
                }
                Text("\(report.isAsk ? "Asked by" : report.isAppeal ? "Appeal from" : "Reported by") \(report.reporterName) · \(report.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            .padding(.vertical, Space.s4)

            if let group {
                // Just a way in: the group's page shows its host, dates and status.
                NavigationLink {
                    AdminGroupDetailView(group: group,
                                         people: Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                                         showsControls: false)
                } label: {
                    HStack(spacing: Space.s12) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(group.module.homeTint)
                            .frame(width: 36, height: 36)
                            .overlay { BenahIconView(group.module.icon, size: 18).foregroundStyle(group.module.homeText) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text("Open the group")
                                .benahFont(.caption)
                                .foregroundStyle(group.module.color)
                        }
                    }
                }
            } else if isLoadingGroup, report.groupId != nil {
                AdminSkeletonRows(count: 1, style: .log)
            } else if let name = report.groupName {
                Label("\(name) was deleted", systemImage: "trash")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.benah.bgSunken, in: Capsule())
            }
        }
    }

    // MARK: Decide

    /// Who is working on it: Take this report · You're handling it · Fatima is handling it.
    /// The same for a question ("Take this question").
    @ViewBuilder private var handling: some View {
        Section {
            if let handler = report.handlerId {
                if handler == myId {
                    statusBanner("You're handling this \(report.noun)", systemImage: "person.crop.circle.badge.checkmark",
                                 color: Color.benah.brandNavy, tint: Color.benah.brandNavyTint)
                    Button { Task { await release() } } label: {
                        Label("Give it back", systemImage: "arrow.uturn.backward")
                    }
                        .adminActionButton(.secondary)
                        .disabled(isWorking)
                } else {
                    statusBanner("\(report.handlerName ?? "Another admin") is handling this \(report.noun)",
                                 systemImage: "person.crop.circle",
                                 color: Color.benah.textSecondary, tint: Color.benah.bgSunken)
                }
            } else {
                Button { Task { await take() } } label: {
                    if isWorking { ProgressView() } else { Text("Take this \(report.noun)") }
                }
                .adminActionButton()
                .disabled(isWorking)
            }
        } footer: {
            if report.handlerId == nil {
                Text(report.isAsk
                     ? "Take it first to answer it. It moves to your Mine list, and the other admins see that you have it."
                     : "Take it first to resolve it. It moves to your Mine list, and the other admins see that you have it.")
            } else if report.handlerId != myId {
                Text(report.isAsk ? "Only the admin handling a question can answer it."
                                  : "Only the admin handling a report can resolve it.")
            }
        }
    }

    /// A report about the group itself (not a person): the admin can stop new people joining
    /// while they look into it, right here, without going to the group's page.
    @ViewBuilder private var groupReviewSection: some View {
        if let group, report.aboutUserId == nil, !AdminService.mattersWithoutGroup(report) || report.reason == ReportReason.fakeGroup {
            Section {
                // Opens the review page: the button and what's happening in the group.
                // The card draws its own arrow, so the list's arrow is hidden (an invisible
                // link behind the card); otherwise there would be two.
                ZStack {
                    NavigationLink {
                        AdminGroupReviewView(group: group,
                                             names: Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
                    } label: { EmptyView() }
                    .opacity(0)
                    AdminControlCard(title: review != nil ? "Under review"
                                        : group.takesNewPeople ? "Put the group under review" : "Group activity",
                                     detail: review.map { "Since \($0.createdAt.formatted(.dateTime.day().month(.abbreviated))). See what's happening, or end it." }
                                        ?? (group.takesNewPeople
                                            ? "See what's happening in the group, and stop new people joining while you look."
                                            : "See what's happening in the group. Nobody new can join it any more."),
                                     icon: .shield, color: Color.benah.info, tint: Color.benah.infoTint,
                                     showsChevron: true)
                        .allowsHitTesting(false)
                }
                .adminCardRow()
            } header: {
                Text("The group")
            }
            .task(id: group.id) {
                do {
                    for try await item in session.store.listen(GroupReview.self, at: FirestorePath.groupReview(group.id)) {
                        review = item
                    }
                } catch {}
            }
        }
    }

    /// A coloured strip with an icon, instead of a line of text.
    private func statusBanner(_ text: String, systemImage: String, color: Color, tint: Color) -> some View {
        Label {
            Text(text).benahFont(.bodyMStrong).foregroundStyle(color)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(color)
        }
        .padding(Space.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .adminCardRow()
    }

    /// Only the admin who took the report can resolve it.
    @ViewBuilder private var decision: some View {
        handling
        if groupGone {
            Section {
                Label(AdminService.mattersWithoutGroup(report)
                        ? "This group was deleted, but \(report.aboutName ?? "the person it's about") is still on Benah. You can still warn or restrict them."
                        : "This group was deleted, so there's nothing left to fix. Close the report with No action needed.",
                      systemImage: "trash")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
        }
        if report.handlerId != nil, report.handlerId == myId, isLoadingGroup {
            AdminReportSkeleton(hasPayment: report.paymentId != nil, isAppeal: report.isAppeal)
        } else if report.handlerId != nil, report.handlerId == myId {
            ReportedPaymentSection(report: report, group: group, picked: decided, isWorking: isWorking, pick: pickDecision)
            ReportedQattahPaymentSection(report: report, group: group, picked: decided, isWorking: isWorking,
                                         isSaved: isPaymentSaved, pick: pickDecision)
            ReportedLammahSection(report: report, group: $group, groupGone: $groupGone, members: members)
            if report.isAppeal { appealDecision } else { remindHostSection; groupReviewSection; outcomeSections }
        } else if report.handlerId == nil, report.paymentId != nil {
            Text("Take this report to see the payment.").foregroundStyle(Color.benah.textSecondary)
        }
    }

    /// A payment report: before deciding, the admin can ask the host to check the payment.
    @ViewBuilder private var remindHostSection: some View {
        if let group, ReportReason.hostCanCheck(report.reason), group.hostId != report.reporterId {
            Section {
                if let when = report.hostRemindedAt {
                    // One saffron card: what happened, then what to do next.
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Label("Host reminded \(when.formatted(.relative(presentation: .named)))", systemImage: "bell.badge")
                            .benahFont(.bodyMStrong)
                            .foregroundStyle(Color.benah.warning)
                        Text("When they've had time to check, choose below: No action needed if they fixed it, a warning or a restriction if not.")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.benah.brandSaffronTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .adminCardRow()
                } else {
                    Button { Task { await remindHost(group) } } label: {
                        if isWorking { ProgressView() } else { Label("Remind the host", systemImage: "bell") }
                    }
                    // Saffron, so it isn't mistaken for "Give it back" (navy).
                    .adminColorButton(Color.benah.warning, tint: Color.benah.brandSaffronTint)
                    .disabled(isWorking)
                }
            } header: {
                Text("Ask the host to check")
            } footer: {
                if report.hostRemindedAt == nil {
                Text("\(members.first { $0.id == group.hostId }?.fullName ?? "The host") gets a notification to check \(report.reason == ReportReason.wrongAmount ? "the amounts and shares and fix what's wrong" : "the group's details and fix what's wrong"). It doesn't say who reported it. Admins never touch money.")
                }
            }
        }
    }

    private func remindHost(_ group: AdminGroup) async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let now = Date.now
            try await service.remindHost(about: report, host: group.hostId, groupName: group.name, now: now)
            report.hostRemindedAt = now
            done = ReportReason.isPayment(report.reason) ? "The host was asked to check the payment." : "The host was asked to check the group's details."
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// An appeal: lift the restriction, or keep it (both tell the member).
    @ViewBuilder private var appealDecision: some View {
        Section {
            if let person, person.isLimited {
                // An info row, not something to tap (29 Dec, Sarah).
                AdminIconRow(icon: "nosign", label: "Now",
                             value: AdminAccountsViewModel.restrictionText(for: person) ?? "Restricted",
                             color: Color.benah.danger, tint: Color.benah.dangerTint)
            }
        } header: {
            Text("Their appeal")
        }
        if person?.isLimited == true {
            Section {
                NoteField(placeholder: "e.g. Thank you for explaining. Please pay on time from now on.",
                          text: $note, icon: "envelope")
            } header: {
                Text("Message to \(report.reporterName) (optional)")
            } footer: {
                Text("Sent with your decision.")
            }
        }
        Section {
            if let person, person.isLimited {
                // Green to lift, red to keep: they don't look like the same button.
                Button { Task { await decideAppeal(lift: true) } } label: {
                    Label("Lift the restriction", systemImage: "checkmark.circle")
                }
                .adminColorButton(Color.benah.textOnBrand, tint: Color.benah.success)
                .disabled(isWorking)
                Button { Task { await decideAppeal(lift: false) } } label: {
                    Label("Keep the restriction", systemImage: "nosign")
                }
                .adminColorButton(Color.benah.danger, tint: Color.benah.dangerTint)
                .disabled(isWorking)
            } else if person != nil {
                Text("\(report.aboutName ?? "This member") isn't restricted any more.")
                    .foregroundStyle(Color.benah.textSecondary)
                Button { Task { await decideAppeal(lift: false) } } label: {
                    Text("Close the appeal")
                }
                .adminActionButton()
                .disabled(isWorking)
            } else {
                Text("Couldn't load this member. Go back and open the appeal again.").foregroundStyle(Color.benah.textSecondary)
            }
        } footer: {
            Text("Asks for Face ID. \(report.reporterName) is told what you decided, with your message if you wrote one, and it's saved in the action log. They can make one appeal for each restriction.")
        }
    }

    @ViewBuilder private var outcomeSections: some View {
        Section {
            ForEach([Report.Outcome.noAction, .warning, .restrict], id: \.self) { option in
                let isOn = option == chosen
                let blocked = nobodyToWarn && option.needsPerson
                Button { chosen = option } label: {
                    HStack(alignment: .top, spacing: Space.s12) {
                        RadioMark(isOn: isOn)
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(outcomeTint(option))
                            .frame(width: 40, height: 40)
                            .overlay { BenahIconView(outcomeIcon(option), size: 18).foregroundStyle(outcomeColor(option)) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                                .benahFont(.bodyMStrong)
                                .foregroundStyle(Color.benah.textPrimary)
                            Text(option.detail(hasMoney: group?.hasMoney ?? false))
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Space.s12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The chosen card takes its colour: yellow warning, red restriction.
                    .background(isOn ? outcomeTint(option) : Color.benah.bgSurface,
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isOn ? outcomeColor(option) : Color.benah.borderDefault, lineWidth: isOn ? 2 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(blocked)
                .opacity(blocked ? 0.45 : 1)
                .adminCardRow()
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        } header: {
            Text("What should happen?")
        } footer: {
            if nobodyToWarn {
                Text("\(report.aboutName ?? "This person") deleted their account, so there's nobody to warn or restrict. Close it with No action needed.")
            }
        }

        if chosen?.needsPerson == true {
            Section {
                if members.isEmpty {
                    Text(report.groupId == nil ? "This report isn't about a group."
                         : groupGone ? "The group was deleted and the report names nobody, so there's nobody to choose. Pick No action needed."
                         : "Couldn't load the members. Go back and open the report again.")
                        .foregroundStyle(Color.benah.textSecondary)
                } else {
                    ForEach(choices) { member in
                        Button { aboutId = member.id } label: {
                            HStack(spacing: Space.s12) {
                                RadioMark(isOn: member.id == aboutId)
                                AvatarView(initials: member.initials)
                                Text(member.fullName)
                                    .benahFont(.bodyMStrong)
                                    .foregroundStyle(Color.benah.textPrimary)
                                Spacer()
                                // Shows who the host is without opening the group (31 Dec, Sarah).
                                if member.id == group?.hostId {
                                    StatusBadge("Host", tone: .neutral, showsDot: false)
                                }
                                if member.id == report.reporterId {
                                    StatusBadge("Reported it", tone: .neutral, showsDot: false)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(member.id == aboutId ? .isSelected : [])
                    }
                    // A report about one person stays about that person: no "Someone else"
                    // (30 Dec, Sarah). A group report lists the members to choose from.
                }
            } header: {
                Text(chosen == .restrict ? "Who gets the restriction?" : "Who gets the warning?")
            } footer: {
                Text(peopleFooter)
            }
        }

        if chosen == .restrict {
            Section("How long?") {
                RestrictionLengthPicker(length: $length)
                    .adminCardRow()
            }
        }

        Section {
            NoteField(placeholder: outcome == .noAction ? "e.g. Sorted out with the host" : "What happened, e.g. rude messages to other members",
                      text: $note,
                      color: chosen == .warning ? Color.benah.warning : chosen == .restrict ? Color.benah.danger : Color.benah.brandNavy,
                      tint: chosen == .warning ? Color.benah.warningTint : chosen == .restrict ? Color.benah.dangerTint : Color.benah.brandNavyTint)
            // Ready-made reasons (29 Dec, Sarah): the message already says "Please follow the
            // group's rules", so the note says what they did. The admin can still edit it.
            if outcome != .noAction {
                // The same choices the member had for this reason, so they match.
                // The same choices the member had for this reason and feature, so they match.
                // A report by the host also shows the host's lines (30 Dec, Sarah).
                let forReason = AdminNoteTemplates.forMember(reason: report.reason, module: report.module,
                                                             byHost: group?.hostId == report.reporterId)
                let ready = decided.map { $0.personId == aboutId ? [$0.note] : [] }
                    ?? (report.reason == ReportReason.markedByMistake ? [PaymentDecision.markedUnpaid] : forReason)
                AdminReasonMenu(note: $note, reasons: ready.isEmpty ? AdminNoteTemplates.behaviour : ready)
            }
        } header: {
            Text("Note (optional)")
        } footer: {
            Text(outcome == .noAction
                 ? "Only admins see the note. The reporter sees it was dealt with in Report a problem."
                 : "Write what they did. The message already asks them to follow the group's rules.\(person?.id == report.reporterId ? "" : " The reporter only sees it was dealt with.")")
        }

        Section {
            if let resolveError {
                Label(resolveError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.benah.danger)
            }
            // The button takes the outcome's colour (29 Dec, Sarah): navy for no action,
            // amber for a warning, red for a restriction.
            Button { error = nil; resolveError = nil; confirm = true } label: {
                if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Resolve report") }
            }
            .adminColorButton(Color.benah.textOnBrand,
                              tint: chosen == .warning ? Color.benah.warning
                                  : chosen == .restrict ? Color.benah.danger : Color.benah.brandNavy)
            .disabled(isWorking || chosen == nil || (outcome.needsPerson && person == nil) || waitsForDecision)
        } footer: {
            Text(waitsForDecision ? "Choose Received or Didn't receive first."
                 : chosen == nil ? "Choose what should happen first."
                 : "Asks for Face ID and is saved in the action log.")
        }
    }

    // Yellow warning, red restriction (like the Restricted card on the Overview).
    private func outcomeIcon(_ o: Report.Outcome) -> BenahIcon {
        switch o { case .noAction: .check; case .warning: .alert; case .restrict: .ban }
    }
    private func outcomeColor(_ o: Report.Outcome) -> Color {
        switch o { case .noAction: Color.benah.brandNavy; case .warning: Color.benah.warning; case .restrict: Color.benah.danger }
    }
    private func outcomeTint(_ o: Report.Outcome) -> Color {
        switch o { case .noAction: Color.benah.brandNavyTint; case .warning: Color.benah.warningTint; case .restrict: Color.benah.dangerTint }
    }
    
    // MARK: A question from a member (Profile → Q&A → Ask a question)

    /// Like a report: take it first, then only you can answer it.
    @ViewBuilder private var questionSection: some View {
        if let reply = report.reply {
            let closed = reply == AdminService.closedQuestionText
            Section(closed ? "Closed" : "Reply") {
                // The answer as a message bubble, or a grey note when it was closed.
                VStack(alignment: .leading, spacing: Space.s8) {
                    Label(closed ? "Closed without a reply" : "Benah Team replied",
                          systemImage: closed ? "xmark.bin" : "bubble.left.fill")
                        .benahFont(.labelM)
                        .foregroundStyle(closed ? Color.benah.textSecondary : Color.benah.brandNavy)
                    if !closed {
                        Text(reply).benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                    }
                    Text([report.resolvedByName, report.repliedAt?.formatted(.dateTime.day().month(.abbreviated).hour().minute())]
                            .compactMap { $0 }.joined(separator: " · "))
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textTertiary)
                }
                .padding(Space.s12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(closed ? Color.benah.bgSunken : Color.benah.brandNavyTint,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .adminCardRow()
            }
        } else if isOpen {
            handling
            if report.handlerId != nil, report.handlerId == myId {
                replyForm
            }
        } else {
            result
        }
    }

    @ViewBuilder private var replyForm: some View {
        Section {
            Menu {
                ForEach(AdminService.savedReplies, id: \.title) { saved in
                    Button(saved.title) { replyText = saved.text }
                }
            } label: {
                Label("Use a saved reply", systemImage: "text.bubble")
            }
            NoteField(placeholder: "Write your reply", text: $replyText, icon: "arrowshape.turn.up.left")
        } header: {
            Text("Reply")
        } footer: {
            Text("\(report.reporterName) gets your reply in a notification and in Profile, under Q&A. You can change a saved reply before sending it.")
        }
        Section {
            Button { Task { await sendReply() } } label: {
                if isWorking { ProgressView() } else { Text("Send reply") }
            }
            .adminActionButton()
            .disabled(isWorking || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button { confirmCloseQuestion = true } label: {
                Text("Close without replying")
            }
            .adminActionButton(.secondary)
            .disabled(isWorking)
        } footer: {
            Text("For spam, a test, or a question asked twice. It isn't deleted, and no notification is sent.")
        }
        .alert("Close this question?", isPresented: $confirmCloseQuestion) {
            Button("Close", role: .destructive) { Task { await closeQuestion() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(report.reporterName) sees it was closed in Profile → Q&A. Nothing is deleted.")
        }
    }

    private func closeQuestion() async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let now = Date.now
            try await service.closeQuestion(report, now: now)
            report.reply = AdminService.closedQuestionText
            report.repliedAt = now
            report.status = .resolved
            report.outcome = .noAction
            report.resolvedAt = now
            report.resolvedById = myId
            report.resolvedByName = session.currentUser?.fullName
            done = nil   // the Closed card below says it
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Already resolved

    /// The outcome as a coloured card (its own colour: navy, yellow warning, red restriction),
    /// then who, about whom, the note and when, each with an icon.
    private var result: some View {
        let o = report.outcome ?? .noAction
        return Section("How it was resolved") {
            HStack(spacing: Space.s12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.benah.bgSurface)
                    .frame(width: 40, height: 40)
                    .overlay { BenahIconView(outcomeIcon(o), size: 18).foregroundStyle(outcomeColor(o)) }
                // A payment that was decided says so, not "No action needed".
                Text(report.outcomeTitle ?? o.title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(outcomeColor(o))
                Spacer()
            }
            .padding(Space.s12)
            .background(outcomeTint(o), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .adminCardRow()
            if let by = report.resolvedByName { AdminIconRow(icon: "person.crop.circle.badge.checkmark", label: "Resolved by", value: by) }
            if let handler = report.handlerName, handler != report.resolvedByName {
                AdminIconRow(icon: "person.crop.circle", label: "Handled by", value: handler)
            }
            if let about = report.aboutName {
                AdminIconRow(icon: "person", label: "About", value: about, color: Color.benah.warning, tint: Color.benah.warningTint)
            }
            if let note = report.writtenNote, !note.isEmpty {
                AdminIconRow(icon: "note.text", label: "Note", value: note)
            }
            if let date = report.resolvedAt {
                AdminIconRow(icon: "clock", label: "When", value: date.formatted(.dateTime.day().month(.abbreviated).hour().minute()),
                             color: Color.benah.textSecondary, tint: Color.benah.bgSunken)
            }
        }
    }

    // MARK: Actions

    private var confirmTitle: String {
        if let decided, !isPaymentSaved {
            let name = person?.fullName ?? "them"
            return switch outcome {
            case .noAction: "\(decided.title)?"
            case .warning: "\(decided.title) and warn \(name)?"
            case .restrict: "\(decided.title) and restrict \(name) \(length == .untilLifted ? "until you lift it" : "for \(length.title)")?"
            }
        }
        return outcomeTitle
    }
    private var outcomeTitle: String {
        switch outcome {
        case .noAction: "Resolve with no action?"
        case .warning: "Send \(person?.fullName ?? "them") a warning?"
        case .restrict: "Restrict \(person?.fullName ?? "them") \(length == .untilLifted ? "until you lift it" : "for \(length.title)")?"
        }
    }

    private var confirmMessage: String {
        if decided != nil, !isPaymentSaved { return "This also closes the report. You can't undo it." }
        return outcomeMessage
    }
    private var outcomeMessage: String {
        switch outcome {
        case .noAction: "\(report.reporterName) sees it was dealt with in Report a problem."
        case .warning: "\(person?.fullName ?? "They") gets a warning notification. \(reporterSees)"
        case .restrict: "\(person?.fullName ?? "They") can't create, join or accept new groups and gets a notification. \(reporterSees)"
        }
    }
    private var reporterSees: String {
        person?.id == report.reporterId ? "They reported this themselves, and also see that it was dealt with."
            : "\(report.reporterName) sees it was dealt with."
    }

    // MARK: Who gets the warning or restriction

    /// The payer and the receiver, once the admin chose or Benah's team decided: either of them may have
    /// made the mistake, also the one who reported it (31 Dec, Sarah).
    private var paymentPeople: [String]? {
        if let decided { return decided.people }
        guard let id = report.paymentId else { return nil }
        switch group?.source {
        case .jamiya(let jamiya):
            guard let payment = jamiya.payments?[id], jamiya.decidedByBenah(payment) else { return nil }
            return [payment.payerId, payment.receiverId]
        case .qattah(let qattah):
            guard let payment = qattah.payments?[id], qattah.decidedByBenah(payment) else { return nil }
            return [payment.payerId, qattah.hostId]
        default: return nil
        }
    }

    private var choices: [AppUser] {
        if let paymentPeople {
            return paymentPeople.compactMap { id in members.first { $0.id == id && $0.role != .admin } }
        }
        if !showsEveryone, let named = members.first(where: { $0.id == report.aboutUserId }) { return [named] }
        // "I marked it as paid by mistake": the mistake is the reporter's own, so they're listed too.
        return members.filter {
            ($0.id != report.reporterId || report.reason == ReportReason.markedByMistake) && $0.role != .admin
        }
    }

    /// The person it's about deleted their account, and there's no one else to choose.
    private var nobodyToWarn: Bool { aboutGone && (paymentPeople == nil || choices.isEmpty) }

    private var peopleFooter: String {
        if let decided, let person = choices.first(where: { $0.id == decided.personId }) {
            return "Suggested: \(person.fullName), \(decided.why)\(person.id == report.reporterId ? " and reported it" : "")."
        }
        if paymentPeople != nil { return "The two people in this payment." }
        if report.aboutUserId != nil, !showsEveryone { return "The person the report is about." }
        return report.reason == ReportReason.markedByMistake
            ? "Members of the group. \(report.reporterName) marked the payment as paid and reported the mistake."
            : "Members of the group, without the person who reported it."
    }

    private func loadGroup() async {
        guard let service = session.adminService, group == nil || isLoadingGroup else { return }
        if group == nil { group = await service.group(for: report) }
        // Stopped because another page opened: it carries on when this one is back.
        if Task.isCancelled { return }
        groupGone = report.groupId != nil && group == nil
        if groupGone, note.isEmpty { note = AdminService.groupDeletedNote }
        let ids = Set((group?.memberIds ?? []) + [report.aboutUserId].compactMap { $0 })
        var found: [AppUser] = []
        for id in ids {
            do {
                if let user = try await session.store.get(AppUser.self, at: FirestorePath.user(id)) {
                    found.append(user)
                } else if id == report.aboutUserId {
                    aboutGone = true   // really not there (not just offline)
                }
            } catch {}
        }
        // A payment also needs its people's names, so they don't show as "Member" first.
        if report.paymentId != nil { await MemberNames.shared.load(Array(ids), from: session.store) }
        if Task.isCancelled { return }
        members = found.sorted { $0.fullName < $1.fullName }
        if aboutId == nil { aboutId = report.aboutUserId }
        chooseNoActionIfDecided()
        isLoadingGroup = false
    }
    
    private func sendReply() async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let now = Date.now
            try await service.reply(to: report, text: replyText, now: now)
            report.reply = String(replyText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
            report.repliedAt = now
            report.status = .resolved
            report.outcome = .noAction
            report.resolvedAt = now
            report.resolvedById = myId
            report.resolvedByName = session.currentUser?.fullName
            done = "Reply sent. \(report.reporterName) was told."
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var myId: String? { session.currentUser?.id }
    /// The reported payment has no answer yet, and it's mine to decide.
    private var waitsForDecision: Bool {
        (ReportedPaymentSection.canDecide(report, in: group, admin: myId)
            || ReportedQattahPaymentSection.canDecide(report, in: group, admin: myId)) && decided == nil
    }

    /// Benah's team already answered this payment (e.g. from the other person's report): nothing is
    /// left to do, so closing it is one tap. The admin can still choose a warning.
    private func chooseNoActionIfDecided() {
        guard isOpen, chosen == nil, let id = report.paymentId else { return }
        let isDecided = switch group?.source {
        case .jamiya(let jamiya): jamiya.payments?[id].map(jamiya.decidedByBenah) ?? false
        case .qattah(let qattah): qattah.payments?[id].map(qattah.decidedByBenah) ?? false
        default: false
        }
        if isDecided { chosen = .noAction }
    }

    /// Received or not (31 Dec, Sarah): only a choice, which can change until Resolve report. No action
    /// needed is chosen with it, and for a warning or restriction, whoever made the mistake.
    private func pickDecision(_ decision: PaymentDecision?) {
        let old = decided
        decided = decision
        resolveError = nil
        if note == old?.note || (decision != nil && note == report.details) { note = "" }
        guard let decision else {
            aboutId = report.aboutUserId
            return
        }
        if chosen == nil { chosen = .noAction }
        aboutId = members.first { $0.id == decision.personId && $0.role != .admin }?.id
        if outcome.needsPerson, note.isEmpty, aboutId != nil { note = decision.note }
    }

    /// Saves the chosen payment answer. False when it wasn't saved, with the reason on the page.
    private func savePayment(_ decision: PaymentDecision, with service: AdminService) async -> Bool {
        do {
            if report.module == .jamiya {
                group = AdminGroup(source: .jamiya(try await service.decide(report, received: decision.received)))
            } else {
                group = AdminGroup(source: .qattah(try await service.decideQattah(report, received: decision.received)))
            }
            isPaymentSaved = true
            return true
        } catch {
            let text = PaymentDecisionChoice.problemText(error)
            if let latest = await service.group(for: report) { group = latest }
            // It was saved, only the answer didn't come back: carry on, never decide twice.
            if await isSaved(decision) {
                isPaymentSaved = true
                return true
            }
            // Someone answered it meanwhile: this choice isn't possible any more.
            if let id = report.paymentId, !canStillMark(id, decision) { pickDecision(nil) }
            resolveError = text
            return false
        }
    }

    private func isSaved(_ decision: PaymentDecision) async -> Bool {
        guard let id = report.paymentId else { return false }
        switch group?.source {
        case .jamiya(let jamiya):
            guard let payment = jamiya.payments?[id] else { return false }
            return payment.answeredBy == myId && payment.status == (decision.received ? .confirmed : .rejected)
        case .qattah(let qattah):
            if let payment = qattah.payments?[id] {
                return payment.answeredBy == myId && payment.status == (decision.received ? .confirmed : .rejected)
            }
            // "Mark as paid": only its receipt says it was taken back.
            let receipt = try? await session.store.get(PaymentRecord.self, at: "\(FirestorePath.payments)/\(id)")
            return receipt?.status == .failed
        default: return false
        }
    }

    private func canStillMark(_ id: String, _ decision: PaymentDecision) -> Bool {
        // A payment the host marked as paid has nothing in the Qattah to check here.
        if case .qattah(let qattah) = group?.source, qattah.payments?[id] == nil { return true }
        return ReportedPaymentSection.canMark(report, received: decision.received, in: group, admin: myId)
            || ReportedQattahPaymentSection.canMark(report, received: decision.received, in: group, admin: myId)
    }

    private func take() async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            report = try await service.take(report)
            pickDecision(nil)
            // The payment may have been answered since this page opened.
            if report.paymentId != nil, let latest = await service.group(for: report) { group = latest }
            chooseNoActionIfDecided()
            error = nil
            done = nil   // the "You're handling this report" banner already says it
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func release() async {
        guard let service = session.adminService else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            report = try await service.release(report)
            pickDecision(nil)
            isPaymentSaved = false
            error = nil
            done = "Given back. It's in New again for any admin."
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func decideAppeal(lift: Bool) async {
        guard let service = session.adminService, let person else { return }
        guard await AdminService.confirmWithFaceID(lift ? "Lift the restriction on \(person.fullName)" : "Keep the restriction") else {
            error = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let now = Date.now
            let keepNote = AdminService.clean(note).map { "Kept: \($0)" } ?? "Restriction kept"
            if lift, person.isLimited {
                _ = try await service.unrestrict(person, keepingAppeal: report.id,
                                                 liftNote: AdminService.clean(note), now: now)
            }
            let decision = lift ? "Restriction lifted" : keepNote
            try await service.resolve(report, outcome: .noAction, person: lift ? nil : person, length: .week,
                                      note: decision, now: now)
            AdminService.resolving(&report, outcome: .noAction, person: nil, note: decision, at: now,
                                   by: myId, name: session.currentUser?.fullName)
            done = lift ? "Lifted. \(person.fullName) was told by a notification." : "Kept. \(person.fullName) was told."
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Saves the payment answer first (if one was chosen), then the action, and closes the report.
    /// If only the first part worked, tapping again does the rest.
    private func resolve() async {
        guard let service = session.adminService else { return }
        guard await AdminService.confirmWithFaceID("Resolve this report") else {
            resolveError = AdminError.notConfirmed.errorDescription
            return
        }
        isWorking = true
        defer { isWorking = false }
        resolveError = nil
        if let decided, !isPaymentSaved {
            guard await savePayment(decided, with: service) else { return }
        }
        do {
            let now = Date.now
            // With no action, the report says what was decided about the payment.
            let written = AdminService.clean(note)
            let saved = decided.flatMap { outcome == .noAction ? ReportReason.decision(received: $0.received, note: written) : nil } ?? written
            try await service.resolve(report, outcome: outcome, person: person, length: length, note: saved ?? "", now: now)
            AdminService.resolving(&report, outcome: outcome, person: person, note: saved.flatMap(AdminService.clean), at: now,
                                   by: myId, name: session.currentUser?.fullName)
            done = decided == nil ? "Resolved: \(outcome.title.lowercased())." : "The payment is saved and the report is closed."
        } catch {
            resolveError = isPaymentSaved
                ? "The payment is saved, but the report isn't closed yet. Tap Resolve report again to finish. (\(error.localizedDescription))"
                : error.localizedDescription
        }
    }
}
