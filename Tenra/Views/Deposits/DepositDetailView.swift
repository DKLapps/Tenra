//
//  DepositDetailView.swift
//  Tenra
//
//  Detail view for deposit accounts. Uses EntityDetailScaffold for hero/info/
//  actions/history composition; deposit-specific interest breakdown lives in
//  the scaffold's `customSections` slot.
//

import OSLog
import SwiftUI

struct DepositDetailView: View {
    let depositsViewModel: DepositsViewModel
    let transactionsViewModel: TransactionsViewModel
    let balanceCoordinator: BalanceCoordinator
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(AppCoordinator.self) private var appCoordinator
    let accountId: String
    @Environment(TimeFilterManager.self) private var timeFilterManager
    @State private var showingEditView = false
    @State private var showingAction: Bool = false
    @State private var showingRateChange = false
    @State private var showingDeleteConfirmation = false
    @State private var showingLinkInterest = false
    @State private var reconciliationError: String? = nil
    @State private var cachedTransactions: [Transaction] = []
    @Environment(\.dismiss) var dismiss
    @Namespace private var depositActionNamespace

    private let logger = Logger(subsystem: "Tenra", category: "DepositDetailView")

    /// Live account lookup — reflects edits (rename, rate change, capitalization toggle)
    /// in real time without re-navigating.
    private var liveAccount: Account? {
        depositsViewModel.getDeposit(by: accountId)
    }

    private var depositInfo: DepositInfo? {
        liveAccount?.depositInfo
    }

    /// Computed once per body evaluation — avoids repeated service calls inside nested functions.
    private var interestToToday: Decimal {
        guard let depositInfo else { return 0 }
        return DepositInterestService.calculateInterestToToday(
            depositInfo: depositInfo,
            accountId: accountId,
            allTransactions: transactionStore.transactions
        )
    }

    private var nextPosting: Date? {
        depositInfo.flatMap { DepositInterestService.nextPostingDate(depositInfo: $0) }
    }

    /// Refresh key bumps on ANY transaction mutation (add/update/delete), not just
    /// count changes — so editing a linked transaction's amount refreshes the cached
    /// list immediately instead of waiting for re-navigation.
    private struct RefreshKey: Equatable {
        let mutationVersion: Int
        let accountId: String
    }

    private var refreshTrigger: RefreshKey {
        // Touch the observable transactions array so the body re-evaluates on any
        // tx mutation (mutationVersion is @ObservationIgnored on its own).
        _ = transactionStore.transactions.count
        return RefreshKey(
            mutationVersion: transactionStore.mutationVersion,
            accountId: accountId
        )
    }

    private func refreshTransactions() async {
        cachedTransactions = transactionStore.transactions
            .filter { $0.accountId == accountId || $0.targetAccountId == accountId }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        Group {
            if let account = liveAccount {
                scaffold(for: account)
            } else {
                EmptyState(
                    icon: "banknote",
                    title: String(localized: "deposit.notFound"),
                    description: String(localized: "emptyState.tryDifferentSearch")
                )
                .navigationTitle(String(localized: "deposit.title"))
            }
        }
        .usageFeature(.deposit)
    }

    @ViewBuilder
    private func scaffold(for account: Account) -> some View {
        let accountsById = Dictionary(
            uniqueKeysWithValues: transactionsViewModel.accounts.map { ($0.id, $0) }
        )

        EntityDetailScaffold(
            navigationTitle: account.name,
            navigationAmount: balanceCoordinator.balances[account.id] ?? account.balance,
            navigationCurrency: account.currency,
            primaryAction: ActionConfig(
                title: String(localized: "account.detail.actions.addTransaction", defaultValue: "Add transaction"),
                systemImage: "plus",
                action: {
                    HapticManager.light()
                    showingAction = true
                }
            ),
            secondaryAction: nil,
            infoRows: [],
            transactions: cachedTransactions,
            historyCurrency: account.currency,
            accountsById: accountsById,
            styleHelper: { tx in
                CategoryStyleHelper.cached(
                    category: tx.category,
                    type: tx.type,
                    customCategories: appCoordinator.categoriesViewModel.customCategories
                )
            },
            viewModel: transactionsViewModel,
            categoriesViewModel: appCoordinator.categoriesViewModel,
            accountsViewModel: depositsViewModel.accountsViewModel,
            balanceCoordinator: balanceCoordinator,
            hero: {
                HeroSection(
                    icon: account.iconSource,
                    title: account.name,
                    primaryAmount: balanceCoordinator.balances[account.id] ?? account.balance,
                    primaryCurrency: account.currency,
                    subtitle: account.depositInfo?.bankName,
                    showBaseConversion: true,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency
                )
            },
            customSections: {
                interestSection(for: account)
            },
            toolbarMenu: {
                depositToolbarMenu
            }
        )
        .heroAccentGlow(icon: account.iconSource)
        .sheet(isPresented: $showingEditView) {
            DepositEditView(
                depositsViewModel: depositsViewModel,
                account: account,
                onSave: { updatedAccount in
                    HapticManager.success()
                    depositsViewModel.updateDeposit(updatedAccount)
                    transactionsViewModel.recalculateBalances(for: [updatedAccount.id])
                    showingEditView = false
                }
            )
        }
        .sheet(isPresented: $showingAction) {
            NavigationStack {
                AccountActionView(
                    transactionsViewModel: transactionsViewModel,
                    accountsViewModel: depositsViewModel.accountsViewModel,
                    account: account,
                    namespace: depositActionNamespace,
                    categoriesViewModel: appCoordinator.categoriesViewModel,
                    isSheet: true
                )
                .environment(timeFilterManager)
            }
            .softScrollEdges()
        }
        .sheet(isPresented: $showingRateChange) {
            DepositRateChangeView(
                account: account,
                onRateChanged: { effectiveFrom, annualRate, note in
                    depositsViewModel.addDepositRateChange(
                        accountId: account.id,
                        effectiveFrom: effectiveFrom,
                        annualRate: annualRate,
                        note: note
                    )
                }
            )
        }
        .sheet(isPresented: $showingLinkInterest) {
            NavigationStack {
                DepositLinkInterestView(
                    deposit: account,
                    depositsViewModel: depositsViewModel,
                    transactionStore: transactionStore,
                    categoriesViewModel: appCoordinator.categoriesViewModel,
                    accountsViewModel: depositsViewModel.accountsViewModel
                )
            }
            .softScrollEdges()
        }
        .alert(String(localized: "deposit.deleteTitle"), isPresented: $showingDeleteConfirmation) {
            Button(String(localized: "button.delete"), role: .destructive) {
                HapticManager.warning()
                depositsViewModel.deleteDeposit(account)
                // Route through SSOT so aggregates, cache, and CoreData stay consistent
                Task {
                    await transactionStore.deleteTransactions(forAccountId: account.id)
                }
                transactionsViewModel.recalculateAccountBalances()
                dismiss()
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "deposit.deleteMessage"))
        }
        .task(id: refreshTrigger) {
            await refreshTransactions()
        }
        .task(id: refreshTrigger) {
            // Reconcile re-runs whenever a deposit-relevant transaction is added/edited/deleted
            // (refreshTrigger counts them). Reconcile is idempotent: it recomputes the interest
            // state from the transactions (DepositInterestService.reconcileDepositInterest).
            var interestTransactions: [Transaction] = []
            depositsViewModel.reconcileDepositInterest(
                for: accountId,
                allTransactions: transactionsViewModel.allTransactions,
                onTransactionCreated: { transaction in
                    interestTransactions.append(transaction)
                }
            )
            for tx in interestTransactions {
                do {
                    _ = try await transactionStore.add(tx)
                } catch {
                    logger.error("Failed to add deposit interest transaction: \(error.localizedDescription)")
                    reconciliationError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Interest section (customSections slot)

    @ViewBuilder
    private func interestSection(for account: Account) -> some View {
        VStack(spacing: AppSpacing.lg) {
            if let error = reconciliationError {
                InlineStatusText(message: error, type: .error)
            }

            if let depositInfo = account.depositInfo {
                // A `FormSection` (DesignKit 8.6.0): the accrual on top as a row of its own, then
                // the details, 12 pt above and below each, the section's divider between them.
                FormSection {
                    // Interest info — uses view-level computed property (computed once per body pass)
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        if let nextPosting = nextPosting {
                            Text(String(
                                format: String(localized: "deposit.postingWithDate", defaultValue: "Posting: %@"),
                                formatDate(nextPosting)
                            ))
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(.secondary)
                        } else {
                            Text(String(localized: "deposit.interestToday"))
                                .font(AppTypography.bodySmall)
                                .foregroundStyle(.secondary)
                        }
                        FormattedAmountText(
                            amount: NSDecimalNumber(decimal: interestToToday).doubleValue,
                            currency: account.currency,
                            fontSize: AppTypography.h4,
                            color: AppColors.accent
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppSpacing.md)

                    // Details
                    UniversalRow(
                        // `deposit.rateAnnual` is a plain suffix ("% годовых" / "% annual"),
                        // NOT a printf format — concatenate to avoid String(format:) dropping the rate.
                        String(localized: "deposit.rate"),
                        icon: "percent",
                        config: .info,
                        accessory: .info("\(formatRate(depositInfo.interestRateAnnual))\(String(localized: "deposit.rateAnnual"))")
                    )
                    UniversalRow(
                        String(localized: "deposit.capitalization"),
                        icon: "arrow.triangle.2.circlepath",
                        config: .info,
                        accessory: .info(depositInfo.capitalizationEnabled
                            ? String(localized: "deposit.capitalizationEnabled")
                            : String(localized: "deposit.capitalizationDisabled"))
                    )
                    UniversalRow(
                        String(localized: "deposit.postingDay"),
                        icon: "calendar.day.timeline.left",
                        config: .info,
                        accessory: .info("\(depositInfo.interestPostingDay)")
                    )
                    UniversalRow(
                        String(localized: "deposit.dayCount.title"),
                        icon: "divide",
                        config: .info,
                        accessory: .info(depositInfo.dayCount.localizedTitle)
                    )
                }
            }
        }
        .screenPadding()
    }

    // MARK: - Toolbar menu

    @ViewBuilder
    private var depositToolbarMenu: some View {
        if let account = liveAccount {
            AskAssistantMenuItem(topic: .deposit(name: account.name))
        }

        Button {
            HapticManager.selection()
            showingEditView = true
        } label: {
            Label(String(localized: "button.edit"), symbol: "pencil")
        }

        Button {
            HapticManager.selection()
            showingRateChange = true
        } label: {
            Label(String(localized: "deposit.changeRate"), symbol: "chart.line.uptrend.xyaxis")
        }

        Button {
            HapticManager.selection()
            showingLinkInterest = true
        } label: {
            Label(
                String(localized: "deposit.linkInterest.title", defaultValue: "Link Interest Payments"),
                symbol: "link.badge.plus"
            )
        }

        Button {
            HapticManager.selection()
            if let id = liveAccount?.id {
                Task {
                    try? await depositsViewModel.recalculateInterest(
                        for: id,
                        transactionStore: transactionStore
                    )
                }
            }
        } label: {
            Label(
                String(localized: "deposit.recalculateInterest", defaultValue: "Recalculate Interest"),
                symbol: "arrow.clockwise"
            )
        }

        Divider()

        Button(role: .destructive) {
            HapticManager.warning()
            showingDeleteConfirmation = true
        } label: {
            Label(String(localized: "button.delete"), symbol: "trash")
        }
    }

    // MARK: - Formatting helpers

    private func formatRate(_ rate: Decimal) -> String {
        NumberDisplay.decimal(NSDecimalNumber(decimal: rate).doubleValue, fractionDigits: 2)
    }

    private func formatDate(_ date: Date) -> String {
        DateFormatters.day(date, includeYear: false)
    }
}


// MARK: - Previews

#Preview("Deposit Detail View") {
    let coordinator = AppCoordinator()

    NavigationStack {
        DepositDetailView(
            depositsViewModel: coordinator.depositsViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator,
            accountId: coordinator.depositsViewModel.deposits.first?.id ?? "test"
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(TimeFilterManager())
    }
}

#Preview("Deposit Detail View - Not Found") {
    let coordinator = AppCoordinator()

    NavigationStack {
        DepositDetailView(
            depositsViewModel: coordinator.depositsViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator,
            accountId: "non-existent"
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(TimeFilterManager())
    }
}
