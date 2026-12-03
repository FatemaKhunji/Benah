// PaymentDemoView.swift
// Developer screen to try the three payment variants before the Jam'iya, Qattah
// and Lammah screens exist. Open it from Profile → Developer → Payments demo.
//
// With sample data, the demo groups are reset every time you open this screen.
// With Firebase, the payment is still saved in `payments/`, but the demo groups
// don't exist there, so no group is marked as paid (that's expected).

import SwiftUI

/// Sample groups and requests that match the Figma payment screens.
enum PaymentDemo {
    /// Figma: PaymentReview-ReceiptBill. Maryam paid the dinner bill; 3 people owe her.
    static func saffronDinner(payerId: String) -> Qattah {
        Qattah(id: "q_saffron", title: "Saffron & Sea dinner", kind: .itemised, hostId: "u_maryam",
               participantIds: ["u_maryam", payerId, "u_ahmed", "u_noor"],
               total: Money(fils: 28_524),
               shares: ["u_maryam": Money(fils: 7_131), payerId: Money(fils: 7_131),
                        "u_ahmed": Money(fils: 7_131), "u_noor": Money(fils: 7_131)],
               paid: ["u_maryam": Money(fils: 7_131), "u_ahmed": Money(fils: 7_131)])
    }

    /// Figma: PaymentReview-LammahCosts. The Lammah's costs are collected in a linked Qattah.
    static func winterCamp(payerId: String) -> Lammah {
        var lammah = SampleData.winterCamp
        lammah.hostId = "u_zainab"
        lammah.linkedQattahId = "q_winter_costs"
        return lammah
    }

    static func winterCampCosts(payerId: String) -> Qattah {
        Qattah(id: "q_winter_costs", title: "Family Winter Camp costs", kind: .custom, hostId: "u_zainab",
               participantIds: ["u_zainab", payerId, "u_ahmed", "u_noor", "u_layla"],
               linkedLammahId: SampleData.winterCamp.id)
    }

    static func jamiyaRequest() -> PaymentRequest {
        let jamiya = SampleData.familyCircle
        let recipient = jamiya.recipient(ofRound: jamiya.currentRound).flatMap(SampleData.user)
        return .jamiyaRound(jamiya, recipientName: recipient?.fullName)
    }

    static func receiptRequest(payerId: String) -> PaymentRequest {
        .qattahShare(saffronDinner(payerId: payerId), payerId: payerId, hostName: "Maryam Ali", breakdown: [
            .money("Your items", Money(fils: 6_650)),
            .money("Service charge (5%)", Money(fils: 333)),
            .money("Discount · split equally", Money(fils: 500), deduction: true),
            .money("VAT (10%)", Money(fils: 648)),
        ])
    }

    static func lammahRequest(payerId: String) -> PaymentRequest {
        .lammahCosts(winterCamp(payerId: payerId), costs: [
            ("1 adult × BHD 18.000", Money(dinars: 18)),
            ("2 children × BHD 9.000", Money(dinars: 18)),
            ("Insurance (refundable)", Money(dinars: 16)),
        ], deadline: Calendar.current.date(byAdding: .day, value: 7, to: .now))
    }

    /// For #Preview.
    static var receiptRequest: PaymentRequest { receiptRequest(payerId: SampleData.fatima.id) }
    static var lammahRequest: PaymentRequest { lammahRequest(payerId: SampleData.fatima.id) }

    /// Puts fresh copies of the demo groups in the SAMPLE store (never in Firebase).
    @MainActor
    static func reset(in session: AppSession) async {
        guard session.backend == .sample, let payerId = session.userId else { return }
        try? await session.store.set(SampleData.familyCircle,
                                     at: "\(FirestorePath.jamiyas)/\(SampleData.familyCircle.id)")
        try? await session.store.set(saffronDinner(payerId: payerId), at: "\(FirestorePath.qattahs)/q_saffron")
        try? await session.store.set(winterCampCosts(payerId: payerId), at: "\(FirestorePath.qattahs)/q_winter_costs")
    }
}

struct PaymentDemoView: View {
    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var payment: PaymentRequest?
    @State private var recent: [PaymentRecord] = []

    var body: some View {
        let payerId = session.userId ?? SampleData.fatima.id
        List {
            Section {
                Text("Payments are simulated: no money moves. Each payment is still saved in `payments/` and marks the group as paid.")
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Section("Try a payment") {
                demoRow(module: .jamiya, title: "Jam'iya round", subtitle: "Family Circle · BHD 50.000",
                        request: PaymentDemo.jamiyaRequest())
                demoRow(module: .qattah, title: "Receipt bill", subtitle: "Saffron & Sea dinner · BHD 7.131",
                        request: PaymentDemo.receiptRequest(payerId: payerId))
                demoRow(module: .lammah, title: "Lammah costs", subtitle: "Family Winter Camp · BHD 52.000",
                        request: PaymentDemo.lammahRequest(payerId: payerId))
            }
            Section("My recent payments") {
                if recent.isEmpty {
                    Text("None yet").foregroundStyle(Color.benah.textSecondary)
                }
                ForEach(recent) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.paidTo ?? record.groupId).benahFont(.bodyMStrong)
                            Text("\(record.method.title) · \(record.reference ?? "")")
                                .benahFont(.caption)
                                .foregroundStyle(Color.benah.textSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(record.amount.formatted()).benahFont(.bodyMStrong)
                            StatusBadge(record.status.rawValue.capitalized, tone: tone(for: record.status))
                        }
                    }
                }
            }
        }
        .navigationTitle("Payments demo")
        .trackScreen("PaymentDemo")
        .fullScreenCover(item: $payment, onDismiss: { Task { await reload() } }) { request in
            PaymentFlowView(request: request) { _ in
                toasts.show("Payment recorded", reduceMotion: reduceMotion)
            }
        }
        .task {
            await PaymentDemo.reset(in: session)
            await reload()
        }
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 80) }
    }

    private func demoRow(module: Module, title: String, subtitle: String, request: PaymentRequest) -> some View {
        Button {
            var request = request
            // On Firebase the demo people (Ahmed, Maryam…) aren't real accounts: don't notify them.
            if session.backend != .sample { request.notifyUserIds = [] }
            payment = request
        } label: {
            HStack(spacing: Space.s12) {
                BenahIconView(module.icon, size: 22)
                    .foregroundStyle(module.color)
                    .frame(width: 40, height: 40)
                    .background(module.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    Text(subtitle).benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                }
                Spacer()
                BenahIconView(.chevron, size: 16).foregroundStyle(Color.benah.textTertiary)
            }
        }
    }

    private func tone(for status: PaymentRecord.Status) -> BadgeTone {
        switch status {
        case .succeeded: .success
        case .failed: .danger
        case .processing: .warning
        }
    }

    private func reload() async {
        guard let uid = session.userId else { return }
        let all = (try? await session.store.list(PaymentRecord.self, in: FirestorePath.payments)) ?? []
        recent = all.filter { $0.payerId == uid }.sorted { $0.createdAt > $1.createdAt }.prefix(10).map { $0 }
    }
}

#Preview {
    NavigationStack { PaymentDemoView() }
        .environment(AppSession.preview)
        .environment(ToastCenter())
}
