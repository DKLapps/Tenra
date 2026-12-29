//
//  IncomeRepairView.swift
//  Tenra
//
//  The recurring income a version before 1.13 saved as expenses (IncomeRepairCard on Home): every
//  record ticked, what the accounts gain, and one button that turns the ticked ones into income
//  (TransactionStore.saveAsIncome). Someone who corrected a balance by hand meanwhile unticks
//  what it covered. Nothing changes before the button.
//

import SwiftUI

struct IncomeRepairView: View {
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(\.dismiss) private var dismiss

    @State private var rows: [Transaction] = []
    @State private var picked: Set<String> = []
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isClosing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if let errorMessage {
                        MessageBanner(message: errorMessage, type: .error)
                    }
                    Text(String(localized: "incomeRepair.message"))
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FormSection {
                        ForEach(rows) { row($0) }
                    }
                    balanceSection
                }
                .screenPadding()
                .padding(.vertical, AppSpacing.md)
            }
            .safeAreaBar(edge: .bottom) {
                DSButton(
                    String(format: String(localized: "incomeRepair.fix"), picked.count),
                    fullWidth: true,
                    isLoading: isSaving,
                    isDisabled: picked.isEmpty,
                    action: fix
                )
                .accessibilityIdentifier("incomeRepair.fix")
                .screenPadding()
                .padding(.bottom, AppSpacing.md)
            }
            .navigationTitle(String(localized: "incomeRepair.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        isClosing = true
                    } label: {
                        Image(symbol: "xmark")
                    }
                    .accessibilityLabel(String(localized: "button.close"))
                }
            }
            .onAppear {
                rows = transactionStore.incomeSavedAsExpense()
                picked = Set(rows.map(\.id))
            }
        }
        // Every record is ticked from the start: unticking some is what a missed swipe would lose.
        .confirmsUnsavedChanges(picked.count != rows.count, request: $isClosing)
    }

    // MARK: - Rows

    private func row(_ transaction: Transaction) -> some View {
        let isPicked = picked.contains(transaction.id)
        return Button {
            HapticManager.selection()
            if isPicked { picked.remove(transaction.id) } else { picked.insert(transaction.id) }
        } label: {
            UniversalRow {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(transaction.description.isEmpty ? transaction.category : transaction.description)
                        .font(AppTypography.h4)
                        .fontWeight(.medium)
                        .foregroundStyle(AppColors.Text.primary)
                        .lineLimit(1)
                    Text(details(of: transaction))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                }
            } trailing: {
                HStack(spacing: AppSpacing.md) {
                    FormattedAmountText(amount: transaction.amount, currency: transaction.currency)
                    SelectionIndicator(isSelected: isPicked)
                }
            }
            // Inside the label: the whole row ticks the record, not only its text.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("incomeRepair.row")
    }

    /// "5 December · Kaspi Gold", with "Planned" for the next one.
    private func details(of transaction: Transaction) -> String {
        let formatter = DateFormatters.dateFormatter
        let day = formatter.date(from: transaction.date).map(DateFormatters.displayDateOmittingCurrentYear) ?? transaction.date
        let account = transaction.accountId.flatMap { transactionStore.accountById[$0]?.name } ?? transaction.accountName
        let isPlanned = transaction.date > formatter.string(from: Date())
        return [day, account, isPlanned ? String(localized: "analytics.planned") : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    @ViewBuilder
    private var balanceSection: some View {
        let changes = transactionStore.balanceChange(savingAsIncome: rows.filter { picked.contains($0.id) })
        if !changes.isEmpty {
            FormSection(
                header: String(localized: "incomeRepair.balance"),
                footer: String(localized: "incomeRepair.balance.note")
            ) {
                ForEach(changes) { change in
                    UniversalRow {
                        Text(change.account.name)
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.primary)
                    } trailing: {
                        FormattedAmountText(
                            amount: change.amount,
                            currency: change.account.currency,
                            color: AppColors.Status.positiveText,
                            sign: .always
                        )
                    }
                }
            }
        }
    }

    // MARK: - Fix

    private func fix() {
        isSaving = true
        errorMessage = nil
        Task {
            let changed = await transactionStore.saveAsIncome(ids: picked)
            isSaving = false
            guard changed > 0 else {
                HapticManager.error()
                errorMessage = String(localized: "incomeRepair.failed")
                return
            }
            HapticManager.success()
            dismiss()
        }
    }
}

#Preview {
    let coordinator = AppCoordinator()
    IncomeRepairView()
        .environment(coordinator.transactionStore)
}
