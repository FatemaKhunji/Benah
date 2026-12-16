// LammahCostBreakdownView.swift
// Figma: CostBreakdownReview, LinkedLammahQattah, LinkedLammahQattah-AfterYourPayment
//        (_GhufranShehab_202406259, _SarahAljannusani_202405883)
// Task: L8 · Costs
//
// What the Lammah costs and what each person coming owes (Lammah.costShares). Members can
// opt in or out of the extras that only some people pay. The host collects the money in a
// Qattah; paying itself happens in the Qattah screens (QattahDetailView).

import SwiftUI

struct LammahCostBreakdownView: View {
    /// The copy the screen was opened with. The screen keeps itself up to date from Firestore.
    let lammah: Lammah

    @Environment(AppSession.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var live: Lammah?
    @State private var isWorking = false
    @State private var openQattahId: String?

    private var current: Lammah { live ?? lammah }
    private var myId: String? { session.currentUser?.id }
    private var isHost: Bool { current.isHost(myId) }
    private var names: MemberNames { MemberNames.shared }
    private var shares: [String: Money] { current.costShares() }
    /// People coming, in the order they joined.
    private var people: [String] { current.attendingIds }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                totalCard
                if !current.optionalCosts.isEmpty { extrasCard }
                sharesCard
                if let cost = current.confirmedVenue?.cost { depositNotice(cost) }
                qattahCard
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s24)
        }
        .benahScreenBackground()
        .navigationTitle("Cost breakdown")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .navigationDestination(item: $openQattahId) { id in
            QattahDetailView(qattahId: id, title: "\(current.title) costs")
        }
        .task { await listen() }
    }

    // MARK: - Cards

    private var totalCard: some View {
        let total = shares.values.reduce(Money.zero, +)
        return VStack(alignment: .leading, spacing: Space.s12) {
            Text("Total to collect").benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            Text(total.formatted()).benahFont(.amountL).foregroundStyle(Color.benah.textPrimary)
            Divider()
            if let venue = current.confirmedVenue, let cost = venue.cost {
                InfoRow(label: venue.name, value: cost.price.formatted())
            }
            ForEach(current.optionalCosts.filter(\.isShared)) { item in
                InfoRow(label: item.title, value: item.amount.formatted())
            }
            InfoRow(label: "Adults coming", value: "\(people.count)")
            InfoRow(label: "Children under 12", value: "\(current.childrenComing)")
            if current.confirmedVenue?.cost?.split == .weighted {
                Text("Adult 1.0 share · child under 12 0.5 share")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .benahCard()
    }

    private var extrasCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Extra costs").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            ForEach(current.optionalCosts) { item in
                if item.isShared {
                    InfoRow(label: "\(item.title) · shared", value: item.amount.formatted())
                } else {
                    Toggle(isOn: optInBinding(item)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            Text("\(item.amount.formatted()) each · \(item.optedIn.count) in")
                                .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                        }
                    }
                    .toggleStyle(.benah)
                    .disabled(isWorking || myId.map { current.attendance?[$0] != true } ?? true)
                }
            }
            if current.optionalCosts.contains(where: { !$0.isShared }) && current.attendance?[myId ?? ""] != true {
                Text("Say you're coming first, then you can opt in.")
                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
            }
        }
        .benahCard()
    }

    private var sharesCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Each person's share").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
            if people.isEmpty {
                Text("Nobody has said they're coming yet.")
                    .benahFont(.bodyM).foregroundStyle(Color.benah.textSecondary)
            } else {
                ForEach(people, id: \.self) { id in
                    HStack(spacing: Space.s12) {
                        AvatarView(initials: names.name(id).initials)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(names.display(id, me: myId)).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                            if let kids = current.childrenCount[id], kids > 0 {
                                Text("+ \(kids) \(kids == 1 ? "child" : "children")")
                                    .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                            }
                        }
                        Spacer(minLength: Space.s8)
                        Text((shares[id] ?? .zero).formatted()).benahFont(.bodyMStrong).foregroundStyle(Color.benah.textPrimary)
                    }
                }
            }
        }
        .benahCard()
        .task(id: current.participantIds) { await names.load(current.participantIds, from: session.store) }
    }

    private func depositNotice(_ cost: VenueCost) -> some View {
        var lines: [String] = []
        if let deposit = cost.deposit {
            lines.append("Deposit \(deposit.formatted())" + (cost.depositDeadline.map { " due \($0.lammahShortDay)" } ?? ""))
        }
        if let insurance = cost.insurance { lines.append("Insurance \(insurance.formatted()) is returned after the Lammah") }
        return Group {
            if !lines.isEmpty {
                NoticeCard(icon: .info, title: "Good to know", message: lines.joined(separator: ". ") + ".", tone: .info)
            }
        }
    }

    @ViewBuilder
    private var qattahCard: some View {
        if let qattahId = current.linkedQattahId {
            VStack(alignment: .leading, spacing: Space.s12) {
                HStack(spacing: Space.s12) {
                    LammahIconTile(icon: .link)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Collected in a Qattah").benahFont(.title3).foregroundStyle(Color.benah.textPrimary)
                        Text("Pay your share and see who has paid.")
                            .benahFont(.caption).foregroundStyle(Color.benah.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                Button("Open the Qattah") { openQattahId = qattahId }
                    .buttonStyle(.benah(.secondary))
            }
            .benahCard()
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isHost && current.linkedQattahId == nil && !people.isEmpty {
            BottomActionBar {
                Button {
                    Task { await collect() }
                } label: {
                    if isWorking { ProgressView().tint(Color.benah.textOnBrand) } else { Text("Collect in a Qattah") }
                }
                .buttonStyle(.benah(.primary))
                .disabled(isWorking)
            }
        }
    }

    // MARK: - Data

    private func optInBinding(_ item: CostItem) -> Binding<Bool> {
        Binding(
            get: { myId.map { item.optedIn.contains($0) } ?? false },
            set: { isIn in Task { await setOptIn(item, isIn) } }
        )
    }

    private func setOptIn(_ item: CostItem, _ isIn: Bool) async {
        guard let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await LammahService(store: session.store, me: me).optIn(lammah.id, costId: item.id, isIn)
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func collect() async {
        guard let me = session.currentUser else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let id = try await LammahService(store: session.store, me: me).createCostQattah(lammah.id)
            toasts.show("Shares sent. Everyone coming can pay in the Qattah.", tone: .success, reduceMotion: reduceMotion)
            openQattahId = id
        } catch {
            toasts.show(error.localizedDescription, tone: .danger, reduceMotion: reduceMotion)
        }
    }

    private func listen() async {
        guard let me = session.currentUser else { return }
        do {
            for try await latest in LammahService(store: session.store, me: me).watch(lammah.id) {
                if let latest { live = latest }
            }
        } catch {
            print("⚠️ Lammah costs: \(error)")
        }
    }
}
