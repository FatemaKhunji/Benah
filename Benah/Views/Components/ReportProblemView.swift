// ReportProblemView.swift
// Task G2 (Ghufran Shehab): "Report a problem" from the group menu.
// Saves a Report to the reports collection; admins see it in X2.
//
// 27 Dec (Sarah, agreed with Ghufran, tutor feedback): the reasons are a list you tap, and
// when the problem is about a person ("Someone isn't paying", "A member is behaving badly"…)
// you choose who from the group's members. It's in Jam'iya, Lammah and Qattah.

import SwiftUI

struct ReportProblemView: View {
    let groupId: String
    let groupName: String
    let module: Module?
    /// The group's members, so a report can say who it's about (I'm left out of the list).
    let memberIds: [String]
    /// Opened from this payment's details. The admin who takes the report can then see it.
    let payment: JamiyaPayment?
    /// Or opened from a Qattah payment (30 Dec, Sarah): the same, for the payer or the host.
    let qattahPayment: QattahPayment?
    /// Or, as the Qattah's host, from a payment that already counts as paid: its receipt (31 Dec).
    let qattahReceipt: PaymentRecord?
    /// The host of that Qattah: they receive its payments.
    let qattahHostId: String?
    private var paymentId: String? { payment?.id ?? qattahPayment?.id ?? qattahReceipt?.id }
    private var fromPayment: Bool { paymentId != nil }
    private var paymentHasProof: Bool { payment?.hasProof ?? qattahPayment?.hasProof ?? (qattahReceipt?.screenshotBase64 != nil) }

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var reason: String
    @State private var aboutId: String?
    @State private var details: String
    @State private var isSending = false
    /// My reports about this group (last 30 days), newest first: their progress shows at the top.
    @State private var mine: [Report] = []

    private var names: MemberNames { MemberNames.shared }
    /// From a payment's details: one open report per payment, so it isn't sent again and again.
    private var openOne: Report? {
        guard fromPayment else { return nil }
        return mine.first { $0.status == .open && $0.paymentId == paymentId }
    }
    /// From the group's menu (31 Dec, Sarah): the same person can be reported again for a
    /// different problem while the first report is open, but not twice for the same one.
    private func isReported(_ item: String) -> Bool {
        guard !fromPayment, target == .person, let aboutId else { return false }
        return mine.hasOpenReport(about: aboutId, reason: item)
    }
    private var groupIsReported: Bool {
        mine.contains { $0.status == .open && $0.paymentId == nil && $0.aboutUserId == nil }
    }
    /// Open reports first, then the newest done ones (3 rows at least).
    /// From a payment, only the reports about it: older ones about other things pushed the reasons down.
    private var shownReports: [Report] {
        let listed = fromPayment ? mine.filter { $0.paymentId == paymentId } : mine
        let open = listed.filter { $0.status == .open }
        let done = listed.filter { $0.status != .open }
        return open + done.prefix(max(0, 3 - open.count))
    }

    /// `reason` and `details` ("Tell us more") are only what the form starts with. Both can be changed.
    init(groupId: String, groupName: String, module: Module? = nil, memberIds: [String] = [],
         payment: JamiyaPayment? = nil, qattahPayment: QattahPayment? = nil,
         qattahReceipt: PaymentRecord? = nil, qattahHostId: String? = nil,
         reason: String = "", details: String = "") {
        self.groupId = groupId
        self.groupName = groupName
        self.module = module
        self.memberIds = memberIds
        self.payment = payment
        self.qattahPayment = qattahPayment
        self.qattahReceipt = qattahReceipt
        self.qattahHostId = qattahHostId
        _reason = State(initialValue: reason)
        _details = State(initialValue: details)
    }

    /// The group itself, or a person in it: the first question.
    enum Target: Hashable { case group, person }
    @State private var target: Target?
    @State private var isWaiting = false
    /// The host made the group, so they report people in it, not the group (29 Dec, Sarah).
    @State private var hostId: String?
    private var iAmHost: Bool { hostId != nil && hostId == session.currentUser?.id }

    /// Payments only come up where money moves now: a running Jam'iya, or a Qattah.
    private var hasMoney: Bool {
        switch module {
        case .jamiya: !isWaiting
        case .qattah: true
        case .lammah, nil: false
        }
    }
    /// From a payment's details (Fatima's screen) the reasons are the payment ones, as before.
    private var reasons: [String] {
        if let payment { return ReportReason.forPayment(payment, by: session.currentUser?.id) }
        if let status = qattahPayment?.status ?? (qattahReceipt == nil ? nil : QattahPayment.Status.confirmed) {
            return ReportReason.forQattahPayment(status, byHost: qattahHostId == session.currentUser?.id)
        }
        if fromPayment { return ReportReason.choices(for: module) }
        switch target {
        case .group: return ReportReason.groupReasons(hasMoney: hasMoney)
        case .person: return ReportReason.personReasons(hasMoney: hasMoney, byHost: iAmHost, module: module)
        case nil: return []
        }
    }
    private var others: [String] { memberIds.filter { $0 != session.currentUser?.id } }
    /// A person report names who; from a payment, only the reasons about a person ask.
    private var asksWho: Bool {
        !others.isEmpty && (!fromPayment ? target == .person : ReportReason.isAboutPerson(reason))
    }
    /// "Something else" must say what happened; the other reasons explain themselves.
    private var needsDetails: Bool { reason == ReportReason.other }
    private var hasDetails: Bool { !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canSend: Bool {
        !reason.isEmpty && !isSending && (!needsDetails || hasDetails)
            && (!asksWho || aboutId != nil || (fromPayment && !ReportReason.needsPerson(reason)))
    }
    /// A person report: the reasons open once they've chosen who.
    private var mustChooseWho: Bool { !fromPayment && target == .person && !others.isEmpty && aboutId == nil }

    var body: some View {
        NavigationStack {
            Form {
                if !shownReports.isEmpty {
                    Section {
                        ForEach(shownReports) { ReportProgressRow(report: $0) }
                    } header: {
                        Text(shownReports.count == 1 ? "Your report" : "Your reports")
                    } footer: {
                        if openOne != nil {
                            Text("You can report this payment again once this report is dealt with. If it's urgent, add to it in Profile → Q&A → Ask a question.")
                        }
                    }
                }
                // The updates stay on top, and a new report can still be sent below them.
                if openOne == nil { form }
            }
            .navigationTitle("Report a problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(openOne == nil ? "Cancel" : "Done") { dismiss() }
                }
            }
            .task {
                await names.load(memberIds, from: session.store)
                await loadMine()
                if !fromPayment {
                    switch module {
                    case .jamiya:
                        if let j = try? await session.store.get(Jamiya.self, at: "\(FirestorePath.jamiyas)/\(groupId)") {
                            isWaiting = j.status == .waiting
                            hostId = j.hostId
                        }
                    case .lammah:
                        hostId = (try? await session.store.get(Lammah.self, at: "\(FirestorePath.lammahs)/\(groupId)"))?.hostId
                    case .qattah:
                        hostId = (try? await session.store.get(Qattah.self, at: "\(FirestorePath.qattahs)/\(groupId)"))?.hostId
                    case nil:
                        break
                    }
                    if iAmHost { target = .person }
                }
            }
        }
    }

    /// The reasons, who it's about, details and Send.
    @ViewBuilder private var form: some View {
                // Said first, in one line: the group never knows.
                Section {
                    Label("Anonymous to the group. They won't know you reported it.", systemImage: "eye.slash")
                        .benahFont(.caption)
                        .foregroundStyle(Color.benah.textSecondary)
                }
                // Two buttons with icons (29 Dec, Sarah). A host only reports people.
                if !fromPayment, !iAmHost {
                    Section {
                        HStack(spacing: Space.s12) {
                            choiceCard("The group", icon: module?.icon ?? .users, isOn: target == .group,
                                       note: groupIsReported ? "Already reported" : nil) {
                                target = target == .group ? nil : .group; reason = ""; aboutId = nil   // tap again to undo
                            }
                            if !others.isEmpty {
                                choiceCard("A person in it", icon: .user, isOn: target == .person) {
                                    target = target == .person ? nil : .person; reason = ""; aboutId = nil
                                }
                            }
                        }
                        // Kept inside the row with room on every side, so the 2 pt border is
                        // never cut, even on the small iPhone (30 Dec, Sarah).
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2))
                    } header: {
                        Text(mine.contains { $0.status == .open } ? "Report something else" : "What's it about?")
                    }
                }

                if !fromPayment, target == .person, !others.isEmpty {
                    Section {
                        ForEach(others, id: \.self) { id in
                            memberRow(id)
                        }
                    } header: {
                        Text("Who is it about?")
                    } footer: {
                        Text("You can report the same person again for a different problem. They aren't told who reported them.")
                    }
                }

                // The reasons as a list with arrows (like Instagram's): each opens
                // "Tell us more", where the report is sent.
                if !reasons.isEmpty {
                    Section {
                        ForEach(reasons, id: \.self) { item in
                            let taken = isReported(item)
                            let isOff = mustChooseWho || taken
                            NavigationLink {
                                detailsPage(item)
                            } label: {
                                HStack(spacing: Space.s12) {
                                    let look = ReasonLook(item)
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isOff ? Color.benah.bgSunken : look.tint)
                                        .frame(width: 36, height: 36)
                                        .overlay {
                                            Image(systemName: look.icon)
                                                .foregroundStyle(isOff ? Color.benah.textTertiary : look.color)
                                        }
                                    Text(item)
                                        .benahFont(.bodyM)
                                        .foregroundStyle(isOff ? Color.benah.textTertiary : Color.benah.textPrimary)
                                    if taken {
                                        Spacer(minLength: Space.s8)
                                        StatusBadge("Already reported", tone: .warning, showsDot: false)
                                    }
                                }
                            }
                            .disabled(isOff)
                        }
                    } header: {
                        Text("What's wrong?")
                    } footer: {
                        if mustChooseWho {
                            Text("Choose who it's about first.")
                        } else if reasons.contains(where: isReported) {
                            Text("You can report the same problem again once that report is dealt with.")
                        }
                    }
                }
    }

    /// The last step: what they chose, who (from a payment, when it's about a person), a box
    /// (required for "Something else") and Send.
    private func detailsPage(_ item: String) -> some View {
        Form {
            Section {
                Text(item)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
            } header: {
                Text("You're reporting")
            }

            if fromPayment, ReportReason.isAboutPerson(item), !others.isEmpty {
                Section {
                    ForEach(others, id: \.self) { id in memberRow(id) }
                } header: {
                    Text("Who is it about?")
                } footer: {
                    Text("They aren't told who reported them.")
                }
            }

            Section {
                NoteField(placeholder: item == ReportReason.other ? "Tell us what happened" : "Anything else? (optional)",
                          text: $details)
                // The same words the admin uses in a warning (29 Dec, Sarah). Still editable.
                let suggestions = AdminNoteTemplates.forMember(reason: item, module: module, byHost: iAmHost)
                if !suggestions.isEmpty {
                    AdminReasonMenu(note: $details, reasons: suggestions, title: "Choose what happened")
                }
            } header: {
                Text(item == ReportReason.other ? "What happened?" : "Tell us more")
            } footer: {
                VStack(alignment: .leading, spacing: Space.s4) {
                    if item == ReportReason.other {
                        Text("Write a few words so the Benah team knows what it's about.")
                    }
                    Text("A Benah administrator will look at it. Its progress shows under Report a problem.")
                    if fromPayment {
                        Text("Benah's team will see this payment\(paymentHasProof ? " and its screenshot" : "").")
                    } else if ReportReason.isPayment(item) {
                        // Two ways in (31 Dec, Sarah): from the payment is better for one payment.
                        Text("About one payment? Report it from the payment itself (tap it in the group, then Report). The Benah team then sees that payment and can decide if it arrived.")
                    }
                }
            }

            Section {
                Button { Task { await send() } } label: {
                    if isSending { ProgressView() } else { Text("Send report") }
                }
                .buttonStyle(.benah(.destructive))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .disabled(!canSend)
            }
        }
        .scrollContentBackground(.hidden)
        .benahScreenBackground()
        .navigationTitle("Tell us more")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if reason != item { reason = item; details = "" }
            if fromPayment, !ReportReason.isAboutPerson(item) { aboutId = nil }
            // The payment already says who: chosen for them, and they can still change it.
            let person = payment.flatMap { ReportReason.person(in: $0, for: item) }
                ?? qattahPayment.flatMap { ReportReason.person(inQattahPaymentBy: $0.payerId, host: qattahHostId, for: item) }
            if aboutId == nil, let person, others.contains(person) { aboutId = person }
        }
    }

    /// Reads my own reports (the rules let me read only mine) and keeps this group's.
    private func loadMine() async {
        guard let me = session.currentUser?.id else { return }
        // If they can't be read now, what was already loaded stays.
        guard let all = try? await session.store.list(Report.self, in: FirestorePath.reports,
                                                      whereField: "reporterId", equals: me) else { return }
        let monthAgo = Date.now.addingTimeInterval(-30 * 24 * 3600)
        mine = all.filter { $0.groupId == groupId && !$0.isAppeal && !$0.isAsk
                            && ($0.status == .open || ($0.resolvedAt ?? $0.createdAt) > monthAgo) }
                  .sorted { $0.createdAt > $1.createdAt }
    }

    /// "The group" / "A person in it" as a card button with an icon. With a note
    /// ("Already reported") it can't be chosen.
    private func choiceCard(_ title: String, icon: BenahIcon, isOn: Bool, note: String? = nil,
                            action: @escaping () -> Void) -> some View {
        let off = note != nil
        // The group shows its feature's icon and colour; a person is navy (30 Dec, Sarah).
        let isGroup = title == "The group"
        let color = isGroup ? (module?.homeText ?? Color.benah.brandNavy) : Color.benah.brandNavy
        let tint = isGroup ? (module?.homeTint ?? Color.benah.brandNavyTint) : Color.benah.brandNavyTint
        return Button(action: action) {
            VStack(spacing: Space.s8) {
                BenahIconView(icon, size: 22)
                    .foregroundStyle(off ? Color.benah.textTertiary : isOn ? Color.benah.textOnBrand : color)
                    .frame(width: 52, height: 52)
                    .background(off ? Color.benah.bgSunken : isOn ? color : tint, in: Circle())
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(off ? Color.benah.textTertiary : Color.benah.textPrimary)
                if let note { StatusBadge(note, tone: .warning, showsDot: false) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, Space.s16)
            .background(Color.benah.bgSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isOn && !off ? color : Color.benah.borderDefault, lineWidth: isOn && !off ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(off)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// A member with their initials picture, like the payments list and the admin's page.
    /// Someone with open reports from me (from the group's menu) says "Already reported". They can still
    /// be chosen, for a different problem (31 Dec, Sarah).
    private func memberRow(_ id: String) -> some View {
        let isReported = !fromPayment && !mine.openReports(about: id).isEmpty
        // Tap the chosen person again to undo the choice (30 Dec, Sarah).
        return Button { aboutId = aboutId == id ? nil : id } label: {
            HStack(spacing: Space.s12) {
                RadioMark(isOn: aboutId == id)
                AvatarView(initials: names.name(id).initials)
                Text(names.name(id))
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if isReported {
                    // On one line: a long name wraps instead.
                    StatusBadge("Already reported", tone: .warning, showsDot: false)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aboutId == id ? .isSelected : [])
    }

    /// Saves the report to Firestore: reports/{new id}, or the payment's own report id.
    private func send() async {
        guard let user = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        let about = asksWho ? aboutId : nil
        // Read again just before sending, in case my reports were still loading or I sent the
        // same one from another phone.
        if !fromPayment {
            await loadMine()
            let isRepeat = about.map { mine.hasOpenReport(about: $0, reason: reason, details: details) }
                ?? (target == .group && groupIsReported)
            if isRepeat {
                toasts.show("You already reported this. You can send it again once that report is dealt with.", tone: .danger)
                return
            }
        }
        let newId = session.store.newId()
        var report = Report(id: newId,
                            reporterId: user.id,
                            reporterName: user.fullName,
                            module: module,
                            groupId: groupId,
                            groupName: groupName,
                            aboutUserId: about,
                            aboutName: about.map { names.name($0) },
                            paymentId: paymentId,
                            reason: reason,
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            // A sent report can't be changed. So if I already reported this payment, the next id is
            // tried: the admin can decide from the first two, a later one is only read.
            let ids = (paymentId.map { [Report.id(forPayment: $0, by: user.id), Report.secondId(forPayment: $0, by: user.id)] } ?? []) + [newId]
            for id in ids {
                report.id = id
                do {
                    let reportPath = "\(FirestorePath.reports)/\(id)"
                    if groupId.isEmpty {
                        try await session.store.set(report, at: reportPath)
                    } else {
                        let holdPath = FirestorePath.groupHold(groupId)
                        // A group's existing open report hold protects subsequent reports too.
                        // The server checks it when accepting the report.
                        if let hold = try await session.store.get(GroupHold.self, at: holdPath),
                           hold.reportId != GroupHold.review {
                            do {
                                try await session.store.set(report, at: reportPath)
                            } catch let error as NSError where error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                                // The old hold may just have expired. Save the new report and hold together.
                                try await session.store.writeTogether([
                                    BatchWrite(path: reportPath, value: report),
                                    BatchWrite(path: holdPath, value: GroupHold(id: groupId, reportId: id))
                                ])
                            }
                        } else {
                            try await session.store.writeTogether([
                                BatchWrite(path: reportPath, value: report),
                                BatchWrite(path: holdPath, value: GroupHold(id: groupId, reportId: id))
                            ])
                        }
                    }
                    break
                } catch let error as NSError where id != newId && error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                    continue
                }
            }
            // A hold, so the reported person can't delete their account while it's open.
            if let about {
                try? await session.store.set(ReportHold(id: report.id, userId: about),
                                             at: FirestorePath.reportHold(report.id))
            }
            toasts.show("Thanks. Your report was sent.")
            dismiss()
        } catch {
            toasts.show("Couldn't send. Try again.", tone: .danger)
        }
    }
}

/// An icon and a colour for each reason, so the list is quick to scan: red for scams,
/// orange for money, blue for information, purple for behaviour, grey for anything else.
struct ReasonLook {
    let icon: String
    let color: Color
    let tint: Color

    init(_ reason: String) {
        switch reason {
        case ReportReason.fakeGroup, ReportReason.fakeProof:
            (icon, color, tint) = ("exclamationmark.shield", Color.benah.danger, Color.benah.dangerTint)
        case ReportReason.notPaying, ReportReason.wrongAmount, ReportReason.paidNotConfirmed, ReportReason.saidNotReceived,
             ReportReason.markedByMistake, ReportReason.legacyPayment:
            (icon, color, tint) = ("banknote", Color.benah.warning, Color.benah.warningTint)
        case ReportReason.wrongInfo:
            (icon, color, tint) = ("info.circle", Color.benah.info, Color.benah.infoTint)
        case ReportReason.stranger, ReportReason.behaviour:
            (icon, color, tint) = ("person.crop.circle.badge.exclamationmark", Color.benah.jamiya, Color.benah.jamiyaTint)
        default:
            (icon, color, tint) = ("ellipsis.bubble", Color.benah.textSecondary, Color.benah.bgSunken)
        }
    }
}

/// One of my reports as a small timeline (Sarah's sketch, 28 Dec): the reason on top, then
/// ● Sent [date] → ● An admin is looking at it → ● Done. Steps not reached yet are grey.
struct ReportProgressRow: View {
    let report: Report

    private var isTaken: Bool { report.handlerId != nil || report.status == .resolved }
    private var isDone: Bool { report.status == .resolved }
    // Whoever reported their own mistake and got a warning doesn't see "About" with their own name.
    private var personName: String? { report.paymentId != nil && report.aboutUserId == report.reporterId ? nil : report.aboutName.flatMap { $0.isEmpty ? nil : $0 } }
    private var aboutText: String {
        if let personName {
            return "About \(personName)" + (report.paymentId != nil ? ", from a payment" : "")
        }
        if report.paymentId != nil { return "About a payment" }
        if let group = report.groupName, !group.isEmpty { return "About the group: \(group)" }
        return "About the group"
    }

    /// Who or what it's about (31 Dec, Sarah): a person has their own picture (ZA), a payment
    /// has the money icon, and the group has no icon, only its name.
    @ViewBuilder private var aboutLine: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if let personName {
                HStack(spacing: Space.s8) {
                    AvatarView(initials: personName.initials, size: .small)
                    Text("About \(personName)")
                }
            }
            if report.paymentId != nil {
                HStack(spacing: Space.s8) {
                    BenahIconView(.banknote, size: 16)
                        .foregroundStyle(Color.benah.warning)
                        .frame(width: 24, height: 24)
                        .background(Color.benah.warningTint, in: Circle())
                    Text(personName == nil ? "About a payment" : "Reported from a payment")
                }
            } else if personName == nil {
                Text(aboutText)
            }
        }
        .benahFont(.caption)
        .foregroundStyle(Color.benah.textSecondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(alignment: .firstTextBaseline) {
                Text(report.reason)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer(minLength: Space.s8)
                StatusBadge(isDone ? "Done" : "Open", tone: isDone ? .success : .warning)
            }
            // Who or what it's about (29 Dec, Sarah), so two reports with the same reason differ.
            aboutLine
            VStack(alignment: .leading, spacing: 0) {
                TimelineRow(isDone: true, color: Color.benah.brandNavy) {
                    HStack(spacing: Space.s8) {
                        Text("Sent").benahFont(.bodyM).foregroundStyle(Color.benah.textPrimary)
                        TimelineChip(text: report.createdAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                    }
                }
                TimelineRow(isDone: isTaken, color: Color.benah.brandNavy) {
                    TimelineChip(text: isTaken ? "An admin is looking at it" : "Waiting for an admin",
                                 color: isTaken ? Color.benah.brandNavy : Color.benah.textSecondary,
                                 tint: isTaken ? Color.benah.brandNavyTint : Color.benah.bgSunken)
                }
                TimelineRow(isDone: isDone, isLast: true, color: Color.benah.success) {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        HStack(spacing: Space.s8) {
                            Text("Done")
                                .benahFont(.bodyM)
                                .foregroundStyle(isDone ? Color.benah.textPrimary : Color.benah.textTertiary)
                            if let at = report.resolvedAt, isDone {
                                TimelineChip(text: at.formatted(.dateTime.day().month(.abbreviated)),
                                             color: Color.benah.success, tint: Color.benah.successTint)
                            }
                        }
                        if isDone, let outcome = report.outcome {
                            let advice = AdminService.moneyAdvice(reason: report.reason, outcome: outcome)
                            if !advice.isEmpty {
                                Text(advice.trimmingCharacters(in: .whitespaces))
                                    .benahFont(.caption)
                                    .foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, Space.s4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(report.reason). \(aboutText). \(isDone ? "Done" : isTaken ? "An admin is looking at it" : "Sent, waiting for an admin").")
    }
}

/// "Report a problem" in red, for a group's ⋯ menu (Lammah and Qattah, where there's no
/// GroupMenu). Opens ReportProblemView.
struct ReportProblemMenuItem: View {
    @Binding var isPresented: Bool

    var body: some View {
        Button(role: .destructive) { isPresented = true } label: {
            Label("Report a problem", systemImage: "exclamationmark.triangle")
        }
    }
}
