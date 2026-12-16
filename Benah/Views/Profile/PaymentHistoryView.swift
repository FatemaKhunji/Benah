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

    var body: some View {
        Group {
            if let viewModel {
                content(viewModel)
            } else {
                ProgressView()
            }
        }
        .benahScreenBackground()
        .navigationTitle("Payment history")
        .navigationBarTitleDisplayMode(.inline)
        .trackScreen("Payment history")
        .task(id: session.userId) {
            let model = viewModel ?? PaymentHistoryViewModel(session: session)
            viewModel = model
            await model.load()
        }
    }

    @ViewBuilder
    private func content(_ viewModel: PaymentHistoryViewModel) -> some View {
        if viewModel.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let message = viewModel.errorMessage {
            ErrorStateView(message: message) { await viewModel.load() }
        } else if viewModel.history.records.isEmpty {
            EmptyStateView(icon: .card, title: "No payments yet",
                           message: "When you pay in a Jam'iya or a Qattah, it shows up here.")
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
                    ModuleDonutChart(shares: viewModel.history.shares(inMonthOf: viewModel.selectedMonth),
                                     total: viewModel.history.total(inMonthOf: viewModel.selectedMonth))
                }

                Section("Payments") {
                    PaymentFilterBar(
                        module: Binding(get: { viewModel.moduleFilter }, set: { viewModel.moduleFilter = $0 }),
                        status: Binding(get: { viewModel.statusFilter }, set: { viewModel.statusFilter = $0 })
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    let payments = monthPayments(viewModel)
                    if payments.isEmpty {
                        Text(viewModel.moduleFilter == nil && viewModel.statusFilter == nil
                             ? "No payments in this month."
                             : "No payments match these filters.")
                            .benahFont(.bodyM)
                            .foregroundStyle(Color.benah.textSecondary)
                    } else {
                        ForEach(payments) { PaymentRow(record: $0, groupName: viewModel.groupNames[$0.groupId]) }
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

    private func monthPayments(_ viewModel: PaymentHistoryViewModel) -> [PaymentRecord] {
        viewModel.history.payments(inMonthOf: viewModel.selectedMonth,
                                   module: viewModel.moduleFilter,
                                   status: viewModel.statusFilter)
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
    let record: PaymentRecord
    let groupName: String?
    var body: some View {
        HStack(spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .benahFont(.bodyMStrong)
                    .foregroundStyle(Color.benah.textPrimary)
                Text(detailText)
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

    private var title: String {
        groupName ?? record.module.displayName
    }

    private var detailText: String {
        var parts = [record.module.displayName]
        if let round = record.round { parts.append("Round \(round)") }
        parts.append(dateText)
        return parts.joined(separator: " · ")
    }

    private var dateText: String {
        let style = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: BenahTime.timeZone)
        return record.createdAt.formatted(style)
    }

    private var statusText: String {
        switch record.status {
        case .succeeded: "Paid"
        case .processing: "Processing"
        case .failed: "Failed"
        }
    }

    private var statusTone: BadgeTone {
        switch record.status {
        case .succeeded: .success
        case .processing: .warning
        case .failed: .danger
        }
    }
}
