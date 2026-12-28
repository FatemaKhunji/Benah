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

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    @State private var reason: String
    @State private var aboutId: String?
    @State private var details: String
    @State private var isSending = false

    private var names: MemberNames { MemberNames.shared }

    /// `reason` and `details` ("Tell us more") are only what the form starts with. Both can be changed.
    init(groupId: String, groupName: String, module: Module? = nil, memberIds: [String] = [],
         payment: JamiyaPayment? = nil, reason: String = "", details: String = "") {
        self.groupId = groupId
        self.groupName = groupName
        self.module = module
        self.memberIds = memberIds
        self.payment = payment
        _reason = State(initialValue: reason)
        _details = State(initialValue: details)
    }

    /// The money reasons only where money moves (Jam'iya, Qattah), see ReportReason.
    private var reasons: [String] { ReportReason.choices(for: module) }
    private var others: [String] { memberIds.filter { $0 != session.currentUser?.id } }
    private var asksWho: Bool { ReportReason.isAboutPerson(reason) && !others.isEmpty }
    /// "Someone isn't paying" and "behaving badly" need a name; the others can leave it empty.
    private var canSend: Bool {
        !reason.isEmpty && !isSending && (!asksWho || !ReportReason.needsPerson(reason) || aboutId != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(reasons, id: \.self) { item in
                        choiceRow(item, isOn: reason == item) {
                            reason = item
                            if !ReportReason.isAboutPerson(item) { aboutId = nil }
                        }
                    }
                } header: {
                    Text("What's wrong?")
                }

                if asksWho {
                    Section {
                        ForEach(others, id: \.self) { id in
                            memberRow(id)
                        }
                    } header: {
                        Text("Who is it about?")
                    } footer: {
                        Text("They aren't told who reported them.")
                    }
                }

                Section {
                    TextField("Tell us more (optional)", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                } footer: {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text("A Benah administrator will look at it and tell you when it's dealt with. \(groupName) won't see who reported it.")
                        if let payment {
                            Text("Benah's team will see this payment\(payment.hasProof ? " and its screenshot" : "").")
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
            .navigationTitle("Report a problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await names.load(memberIds, from: session.store) }
        }
    }

    private func choiceRow(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark").foregroundStyle(Color.benah.brandNavy)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// A member with their initials picture, like the payments list and the admin's page.
    private func memberRow(_ id: String) -> some View {
        Button { aboutId = id } label: {
            HStack(spacing: Space.s12) {
                AvatarView(initials: names.name(id).initials)
                Text(names.name(id))
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Spacer()
                if aboutId == id {
                    BenahIconView(.check, size: 16).foregroundStyle(Color.benah.brandNavy)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(aboutId == id ? .isSelected : [])
    }

    /// Saves the report to Firestore: reports/{new id}, or the payment's own report id.
    private func send() async {
        guard let user = session.currentUser else { return }
        isSending = true
        defer { isSending = false }
        let about = asksWho ? aboutId : nil
        let newId = session.store.newId()
        var report = Report(id: payment.map { Report.id(forPayment: $0.id, by: user.id) } ?? newId,
                            reporterId: user.id,
                            reporterName: user.fullName,
                            module: module,
                            groupId: groupId,
                            groupName: groupName,
                            aboutUserId: about,
                            aboutName: about.map { names.name($0) },
                            paymentId: payment?.id,
                            reason: reason,
                            details: details.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            do {
                try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            } catch let error as NSError where payment != nil && error.domain == "FIRFirestoreErrorDomain" && error.code == 7 {
                // I already reported this payment, and a sent report can't be changed: send a new one.
                report.id = newId
                try await session.store.set(report, at: "\(FirestorePath.reports)/\(report.id)")
            }
            toasts.show("Thanks. Your report was sent.")
            dismiss()
        } catch {
            toasts.show("Couldn't send. Try again.", tone: .danger)
        }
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
