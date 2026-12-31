// PaymentHistoryView.swift
// Profile → Payment history: the month you picked, what you paid in it, and the
// list of your payments. The sums come from PaymentHistory and the loading from
// PaymentHistoryViewModel; this file only draws them.
//
// 📘 Learning note: loading, error, empty, content
// A screen that loads data has four states, and we show exactly one of them:
// a spinner while loading, an error with "Try again", an empty message when
// there is nothing yet, or the real content.

import SwiftUI

struct PaymentHistoryView: View {
    @Environment(AppSession.self) private var session
    @State private var viewModel: PaymentHistoryViewModel?
    @State private var showMonthPicker = false
    @State private var showLimit = false

    var body: some View {
        Group {
            if let viewModel {
                content(viewModel)
            } else {
                PaymentHistorySkeleton()
            }
        }
        // Fill the whole screen, also when there is only the empty or error message.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .benahScreenBackground()
        .navigationTitle("Payment history")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLimit) { SpendingLimitSheet() }
        .trackScreen("Payment history")
        .task(id: session.userId) {
            let model = viewModel ?? PaymentHistoryViewModel(session: session)
            viewModel = model
            await model.load()
            await offerLimitOnce(model)
        }
    }

    @ViewBuilder
    private func content(_ viewModel: PaymentHistoryViewModel) -> some View {
        if viewModel.isLoading {
            PaymentHistorySkeleton()
        } else if let message = viewModel.errorMessage {
            ErrorStateView(message: message) { await viewModel.load() }
        } else if viewModel.history.isEmpty {
            EmptyStateView(icon: .card, title: "No payments yet",
                           message: "When you pay or get paid in a Jam'iya or a Qattah, it shows up here.")
        } else {
            List {
                Section {
                    monthPicker(viewModel)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .alignmentGuide(.listRowSeparatorTrailing) { dimensions in dimensions.width }
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text("Paid this month")
                            .benahFont(.caption)
                            .foregroundStyle(Color.benah.textSecondary)
                        Text(viewModel.history.total(inMonthOf: viewModel.selectedMonth).formatted())
                            .benahFont(.amountL)
                            .foregroundStyle(Color.benah.textPrimary)
                    }
                    limitRow(viewModel)
                    ModuleDonutChart(shares: viewModel.history.shares(inMonthOf: viewModel.selectedMonth),
                                     total: viewModel.history.total(inMonthOf: viewModel.selectedMonth))
                }

                Section("Payments") {
                    PaymentFilterBar(
                        module: Binding(get: { viewModel.moduleFilter }, set: { viewModel.moduleFilter = $0 }),
                        status: Binding(get: { viewModel.statusFilter }, set: { viewModel.statusFilter = $0 }),
                        direction: Binding(get: { viewModel.directionFilter }, set: { viewModel.directionFilter = $0 })
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                .listSectionSpacing(.compact)

                // A section of its own, so the card has round corners at the top too.
                Section {
                    let payments = monthPayments(viewModel)
                    if payments.isEmpty {
                        Text(viewModel.moduleFilter == nil && viewModel.statusFilter == nil && viewModel.directionFilter == nil
                             ? "No payments in this month."
                             : "No payments match these filters.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    } else {
                        ForEach(payments) { entry in
                            NavigationLink {
                                PaymentDetailView(entry: entry, groupName: viewModel.groupNames[entry.record.groupId],
                                                  otherId: viewModel.counterpartId(of: entry))
                            } label: {
                                PaymentRow(entry: entry, groupName: viewModel.groupNames[entry.record.groupId])
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .refreshable { await viewModel.load() }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 80) }
            .sheet(isPresented: $showMonthPicker) {
                MonthPickerSheet(selectedMonth: viewModel.selectedMonth) { viewModel.selectMonth($0) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        PaymentReportView(history: viewModel.history)
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .accessibilityLabel("6-month report")
                }
            }
        }
    }
    
    /// The first time someone opens Payment history with payments in it, offer the monthly limit once.
    private func offerLimitOnce(_ model: PaymentHistoryViewModel) async {
        guard var user = session.currentUser, user.seenLimitPrompt != true,
              !model.history.records.isEmpty else { return }
        user.seenLimitPrompt = true
        try? await session.saveProfile(user)
        try? await Task.sleep(for: .milliseconds(400))
        if user.monthlyLimit == nil { showLimit = true }
    }
    
    /// "Monthly limit  BHD 50.000" with a bar of how much of it is used in the month you're looking at.
    private func limitRow(_ viewModel: PaymentHistoryViewModel) -> some View {
        let limit = session.currentUser?.monthlyLimit
        let spent = viewModel.history.total(inMonthOf: viewModel.selectedMonth)
        return Button { showLimit = true } label: {
            VStack(alignment: .leading, spacing: Space.s8) {
                HStack {
                    Text("Monthly limit")
                        .benahFont(.bodyMStrong)
                        .foregroundStyle(Color.benah.textPrimary)
                    Spacer()
                    HStack(spacing: Space.s4) {
                        Text(limit?.formatted() ?? "Set a limit")
                        Image(systemName: "pencil")
                    }
                    .benahFont(.bodyM)
                    .foregroundStyle(Color.benah.brandNavy)
                }
                if let limit, limit > .zero {
                    ProgressView(value: min(Double(spent.fils) / Double(limit.fils), 1))
                        .tint(spent >= limit ? Color.benah.danger : Color.benah.brandNavy)
                    Text(spent >= limit ? "You reached your limit" : "\(spent.formatted()) of \(limit.formatted())")
                        .benahFont(.caption)
                        .foregroundStyle(spent >= limit ? Color.benah.danger : Color.benah.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func monthPayments(_ viewModel: PaymentHistoryViewModel) -> [PaymentEntry] {
        viewModel.history.entries(inMonthOf: viewModel.selectedMonth,
                                  module: viewModel.moduleFilter,
                                  status: viewModel.statusFilter,
                                  direction: viewModel.directionFilter)
    }

    private func monthPicker(_ viewModel: PaymentHistoryViewModel) -> some View {
        HStack {
            Button { viewModel.showPreviousMonth() } label: {
                BenahIconView(.back, size: 18)
            }
            .foregroundStyle(Color.benah.brandNavy)
            .accessibilityLabel("Previous month")
            Spacer()
            Button { showMonthPicker = true } label: {
                HStack(spacing: Space.s4) {
                    Text(monthTitle(viewModel.selectedMonth))
                        .benahFont(.title3)
                    BenahIconView(.down, size: 14)
                }
                .foregroundStyle(Color.benah.textPrimary)
            }
            .accessibilityLabel("Choose month")
            Spacer()
            Button { viewModel.showNextMonth() } label: {
                BenahIconView(.chevron, size: 18)
            }
            .foregroundStyle(viewModel.canShowNextMonth ? Color.benah.brandNavy : Color.benah.textSecondary.opacity(0.4))
            .disabled(!viewModel.canShowNextMonth)
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.borderless)
    }

    /// "December 2026", in Bahrain time.
    private func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = BenahTime.calendar
        formatter.timeZone = BenahTime.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: date)
    }
}

// MARK: - One payment

private struct PaymentRow: View {
    let entry: PaymentEntry
    let groupName: String?
    private var record: PaymentRecord { entry.record }

    /// The list shows the name, the date, the amount and the status. Everything else is on the
    /// payment's own screen, one tap away.
    var body: some View {
        HStack(spacing: Space.s12) {
            PaymentMethodIcon(method: record.method)
            VStack(alignment: .leading, spacing: 2) {
                Text(groupName ?? record.module.displayName)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(dateText)
                    .benahFont(.caption)
                    .foregroundStyle(Color.benah.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Space.s4) {
                Text(record.amount.formatted())
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                StatusBadge(statusText, tone: statusTone)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var dateText: String {
        record.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: BenahTime.timeZone))
    }

    private var statusText: String {
        if entry.direction == .received { return "Received" }
        switch record.status {
        case .succeeded: return "Paid"
        case .processing: return "Pending"
        case .failed: return "Failed"
        }
    }

    private var statusTone: BadgeTone {
        if entry.direction == .received { return .success }
        switch record.status {
        case .succeeded: return .success
        case .processing: return .warning
        case .failed: return .danger
        }
    }
}

/// Grey placeholder shaped like the Payment history screen while it loads.
private struct PaymentHistorySkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s20) {
            SkeletonBlock(width: 140, height: 20)
            VStack(alignment: .leading, spacing: Space.s8) {
                SkeletonBlock(width: 90, height: 12)
                SkeletonBlock(width: 170, height: 28)
            }
            SkeletonBlock(width: 160, height: 160, cornerRadius: 80)
                .frame(maxWidth: .infinity)
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: Space.s12) {
                    SkeletonBlock(width: 40, height: 40, cornerRadius: 20)
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBlock(width: 140, height: 14)
                        SkeletonBlock(width: 90, height: 12)
                    }
                    Spacer()
                    SkeletonBlock(width: 70, height: 14)
                }
            }
        }
        .padding(Space.s20)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}
