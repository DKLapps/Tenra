//
//  AccountsManagementView.swift
//  Tenra
//
//  Created on 2024
//

import OSLog
import SwiftUI

struct AccountsManagementView: View {
    let accountsViewModel: AccountsViewModel
    let depositsViewModel: DepositsViewModel
    let loansViewModel: LoansViewModel
    let transactionsViewModel: TransactionsViewModel
    /// Set when Ten's "create" button opened this list (AssistantRoute.create): the form for a
    /// new one opens once, through the list's own add path and its Pro gate, with these fields.
    var adding: AgentFormPrefill? = nil
    @State private var startedAdding = false
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(AppCoordinator.self) private var appCoordinator
    @Environment(PremiumManager.self) private var premium
    @Environment(\.dismiss) var dismiss
    @State private var showingAddAccount = false
    @State private var showingPaywall = false
    /// Set when the paywall was opened from the convert-to-deposit flow, so
    /// onUnlocked resumes the conversion instead of the add-account sheet.
    @State private var pendingConvertAccount: Account?
    @State private var editingAccount: Account?
    @State private var navigatingAccount: Account?
    @State private var accountToDelete: Account?
    @State private var showingAccountDeleteDialog = false
    @State private var convertingAccount: Account?
    @State private var linkingInterestDeposit: Account?
    @State private var mode: CardListMode = .browsing
    @State private var selection: Set<String> = []
    @State private var showingBulkDeleteDialog = false
    /// What the accounts counted in the balance hold together; nil until it is first summed.
    @State private var total: Double?

    @Namespace private var accountNamespace

    // Кешируем baseCurrency для оптимизации
    private var baseCurrency: String {
        transactionsViewModel.appSettings.baseCurrency
    }

    private let logger = Logger(subsystem: "Tenra", category: "AccountsManagementView")

    // Filtered and sorted accounts. Loans live in the Loans section and deposits in
    // the dedicated Deposits section — both excluded here.
    private var sortedAccounts: [Account] {
        accountsViewModel.accounts.filter { !$0.isLoan && !$0.isDeposit }.sortedByOrder()
    }

    // MARK: - Methods

    /// New account: the free tier caps regular accounts, Pro is unlimited. The empty-state add
    /// (0 accounts) is never gated; only the (limit+1)-th account routes to the paywall.
    private func addAccount() {
        if FreeLimit.accounts.allowsAnother(kept: sortedAccounts.count, isPro: premium.isPro) {
            showingAddAccount = true
        } else {
            pendingConvertAccount = nil  // this paywall resumes add-account
            showingPaywall = true
        }
    }

    /// A drag in DesignKit's `CardList` reports an `IndexSet` + offset, as `List`'s `onMove`.
    private func moveAccount(from source: IndexSet, to destination: Int) {
        var reordered = sortedAccounts
        reordered.move(fromOffsets: source, toOffset: destination)
        applyReorder(orderedIds: reordered.map(\.id))
    }

    /// Only updates order — bypasses `AccountsViewModel.updateAccount`, which would
    /// trigger a balance recalculation.
    private func applyReorder(orderedIds: [String]) {
        transactionStore.reorderAccounts(orderedIds)
    }

    private func confirmDelete(_ account: Account) {
        HapticManager.warning()
        accountToDelete = account
        showingAccountDeleteDialog = true
    }

    // MARK: - List

    /// The accounts as a stack of cards in their logos' colours: a tap opens one, a pull down
    /// fans them, a long press shows Edit and Delete. Selecting several to delete and changing
    /// the order (the toolbar) need every row whole: there it is a `CardList`.
    private func accountsList(coordinator: BalanceCoordinator) -> some View {
        ScrollView {
            Group {
                if mode == .browsing {
                    VStack(alignment: .leading, spacing: AppSpacing.lg) {
                        totalHeader
                        accountsStack(coordinator: coordinator)
                        FreeLimitRow(.accounts, kept: sortedAccounts.count, action: addAccount)
                    }
                    .transition(.opacity)
                } else {
                    // A tap anywhere on a card opens it (DesignKit 8.5.0's `onOpen`), its padding too.
                    CardList(sortedAccounts, mode: mode, selection: $selection, onMove: moveAccount, onOpen: { navigatingAccount = $0 }) { account in
                        accountCard(account, coordinator: coordinator)
                    }
                    .transition(.opacity)
                }
            }
            .animation(AppAnimation.smooth, value: mode == .browsing)
            .screenPadding()
            .padding(.vertical, AppSpacing.md)
        }
        .task(id: totalKey(coordinator)) {
            total = await AccountsTotal.sum(of: countedAccounts, balances: coordinator.balances, in: baseCurrency)
        }
    }

    // MARK: - Total

    /// The accounts the Finances card sums: without the ones left out of the balance.
    private var countedAccounts: [Account] { sortedAccounts.filter(\.includeInBalance) }

    /// Reading the balances here keeps the total current.
    private func totalKey(_ coordinator: BalanceCoordinator) -> String {
        let parts = countedAccounts.map { "\($0.id):\($0.currency):\(coordinator.balances[$0.id] ?? 0)" }
        return "\(baseCurrency)|\(transactionStore.currencyRatesVersion)|\(parts.joined(separator: ","))"
    }

    private var totalHeader: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            Text(countedAccounts.count == sortedAccounts.count
                 ? String(localized: "accounts.total")
                 : String(localized: "accounts.total.counted"))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
            RedactableAmount(amount: total ?? 0, currency: baseCurrency, isLoading: total == nil)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Stack

    private func accountsStack(coordinator: BalanceCoordinator) -> some View {
        let accounts = sortedAccounts
        return CardStack(accounts, onOpen: { navigatingAccount = $0 }) { account in
            AccountWalletCard(
                account: account,
                balance: coordinator.balances[account.id] ?? 0,
                layout: account.id == accounts.last?.id ? .whole : .covered
            )
            .matchedTransitionSource(id: account.id, in: accountNamespace)
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: AppRadius.xl, style: .continuous))
            .contextMenu { accountMenu(account) }
        }
    }

    private func accountCard(_ account: Account, coordinator: BalanceCoordinator) -> some View {
        AccountRow(
            account: account,
            onEdit: nil,
            balanceCoordinator: coordinator,
            interestToday: depositsViewModel.interestToday(for: account),
            nextPostingDate: depositsViewModel.nextPostingDate(for: account),
            transitionSourceID: account.id,
            transitionNamespace: accountNamespace
        )
        .contextMenu { accountMenu(account) }
    }

    @ViewBuilder private func accountMenu(_ account: Account) -> some View {
        Button {
            editingAccount = account
        } label: {
            Label(String(localized: "button.edit"), symbol: "pencil")
        }

        Button(role: .destructive) {
            confirmDelete(account)
        } label: {
            Label(String(localized: "button.delete"), symbol: "trash")
        }
    }

    var body: some View {
        Group {
            if sortedAccounts.isEmpty {
                MascotEmptyState(
                    icon: "creditcard",
                    title: String(localized: "emptyState.noAccounts"),
                    description: String(localized: "account.emptyDescription"),
                    actionTitle: String(localized: "modal.newAccount"),
                    action: {
                        showingAddAccount = true
                    },
                    line: String(localized: "assistant.empty.accounts")
                )
            } else if let coordinator = accountsViewModel.balanceCoordinator {
                accountsList(coordinator: coordinator)
                    .transition(.skeletonReveal)
            } else {
                // balanceCoordinator not yet initialized — the cards' skeleton in place of the list
                ScrollView {
                    CardStackSkeleton(count: min(sortedAccounts.count, 4))
                        .screenPadding()
                        .padding(.vertical, AppSpacing.md)
                }
                .scrollDisabled(true)
                .transition(.opacity)
            }
        }
        // The list comes into focus where its skeleton was (DesignKit's skeleton reveal).
        .animation(AppAnimation.smooth, value: accountsViewModel.balanceCoordinator == nil)
        .navigationTitle(String(localized: "settings.accounts"))
        .navigationBarTitleDisplayMode(.large)
        // DesignKit 8.0.0: the same toolbar on every list (select, reorder, add; Done;
        // "Delete N" under the list).
        .cardListToolbar(
            mode: $mode,
            selection: $selection,
            allIDs: sortedAccounts.map(\.id),
            addLabel: String(localized: "modal.newAccount"),
            onAdd: addAccount,
            onDeleteSelected: { showingBulkDeleteDialog = true }
        )
        .navigationDestination(item: $navigatingAccount) { account in
            Group {
                if account.isDeposit {
                    DepositDetailView(
                        depositsViewModel: depositsViewModel,
                        transactionsViewModel: transactionsViewModel,
                        balanceCoordinator: appCoordinator.balanceCoordinator,
                        accountId: account.id
                    )
                } else if account.isLoan {
                    LoanDetailView(
                        loansViewModel: loansViewModel,
                        transactionsViewModel: transactionsViewModel,
                        balanceCoordinator: appCoordinator.balanceCoordinator,
                        accountId: account.id
                    )
                } else {
                    AccountDetailView(
                        transactionStore: transactionStore,
                        transactionsViewModel: transactionsViewModel,
                        accountsViewModel: accountsViewModel,
                        categoriesViewModel: appCoordinator.categoriesViewModel,
                        account: account
                    )
                }
            }
            .navigationTransition(.zoom(sourceID: account.id, in: accountNamespace))
        }
        .task {
            // Ten's button: straight into the form, once.
            guard adding != nil, !startedAdding else { return }
            startedAdding = true
            // After the push that brought this list, or the sheet is dropped.
            try? await Task.sleep(for: .milliseconds(450))
            addAccount()
        }
        .paywallSheet(isPresented: $showingPaywall, source: .accountAdd, onUnlocked: {
            // After unlocking Pro, resume the flow the paywall interrupted.
            if let account = pendingConvertAccount {
                pendingConvertAccount = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    convertingAccount = account
                }
            } else {
                showingAddAccount = true
            }
        })
        .sheet(isPresented: $showingAddAccount) {
            AccountEditView(
                accountsViewModel: accountsViewModel,
                transactionsViewModel: transactionsViewModel,
                account: nil,
                onSave: { account in
                    HapticManager.success()
                    Task {
                        await accountsViewModel.addAccount(name: account.name, initialBalance: account.initialBalance ?? 0, currency: account.currency, iconSource: account.iconSource, includeInBalance: account.includeInBalance)
                        transactionsViewModel.syncAccountsFrom(accountsViewModel)
                        showingAddAccount = false
                    }
                },
                onCancel: { showingAddAccount = false },
                prefill: adding
            )
        }
        .sheet(item: $editingAccount) { account in
            Group {
                if account.isDeposit {
                    DepositEditView(
                        depositsViewModel: depositsViewModel,
                        account: account,
                        onSave: { updatedAccount in
                            HapticManager.success()
                            depositsViewModel.updateDeposit(updatedAccount)
                            transactionsViewModel.recalculateAccountBalances()
                            editingAccount = nil
                        },
                        onLinkPayments: {
                            // Close edit sheet first, then present link-interest sheet.
                            let deposit = account
                            editingAccount = nil
                            // Small delay so the sheet dismissal completes cleanly.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                linkingInterestDeposit = deposit
                            }
                        }
                    )
                } else {
                    AccountEditView(
                        accountsViewModel: accountsViewModel,
                        transactionsViewModel: transactionsViewModel,
                        account: account,
                        onSave: { updatedAccount in
                            HapticManager.success()
                            accountsViewModel.updateAccount(updatedAccount)
                            transactionsViewModel.syncAccountsFrom(accountsViewModel)
                            editingAccount = nil
                        },
                        onCancel: { editingAccount = nil },
                        onConvertToDeposit: {
                            let accountToConvert = account
                            editingAccount = nil
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                // One more deposit: the same free limit as a new one
                                // (DepositsListView).
                                if FreeLimit.deposits.allowsAnother(
                                    kept: accountsViewModel.accounts.filter(\.isDeposit).count,
                                    isPro: premium.isPro
                                ) {
                                    convertingAccount = accountToConvert
                                } else {
                                    pendingConvertAccount = accountToConvert
                                    showingPaywall = true
                                }
                            }
                        }
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
        }
        .sheet(item: $linkingInterestDeposit) { deposit in
            NavigationStack {
                DepositLinkInterestView(
                    deposit: deposit,
                    depositsViewModel: depositsViewModel,
                    transactionStore: transactionStore,
                    categoriesViewModel: appCoordinator.categoriesViewModel,
                    accountsViewModel: accountsViewModel
                )
            }
            .softScrollEdges()
        }
        .sheet(item: $convertingAccount) { account in
            DepositEditView(
                depositsViewModel: depositsViewModel,
                account: account,
                onSave: { updatedAccount in
                    HapticManager.success()
                    accountsViewModel.updateDeposit(updatedAccount)
                    var depositTransactions: [Transaction] = []
                    depositsViewModel.reconcileAllDeposits(
                        allTransactions: transactionsViewModel.allTransactions,
                        onTransactionCreated: { transaction in
                            depositTransactions.append(transaction)
                        }
                    )
                    Task {
                        for tx in depositTransactions {
                            do {
                                _ = try await transactionStore.add(tx)
                            } catch {
                                logger.error("Failed to add deposit transaction: \(error.localizedDescription)")
                            }
                        }
                    }
                    convertingAccount = nil
                }
            )
        }
        .alert(
            String(format: String(localized: "bulk.deleteAccounts.title"), selection.count),
            isPresented: $showingBulkDeleteDialog
        ) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "bulk.deleteAccounts.onlyAccounts"), role: .destructive) {
                let ids = selection
                Task {
                    await accountsViewModel.deleteAccounts(ids, deleteTransactions: false)
                    for id in ids {
                        transactionsViewModel.cleanupDeletedAccount(id)
                    }
                    transactionsViewModel.syncAccountsFrom(accountsViewModel)
                }
                withAnimation(AppAnimation.contentSpring) {
                    selection.removeAll()
                    mode = .browsing
                }
            }
            Button(String(localized: "bulk.deleteAccounts.withTransactions"), role: .destructive) {
                let ids = selection
                Task {
                    await accountsViewModel.deleteAccounts(ids, deleteTransactions: true)
                    for id in ids {
                        transactionsViewModel.cleanupDeletedAccount(id)
                    }
                    transactionsViewModel.clearAndRebuildAggregateCache()
                }
                withAnimation(AppAnimation.contentSpring) {
                    selection.removeAll()
                    mode = .browsing
                }
            }
        } message: {
            Text(String(localized: "bulk.deleteAccounts.message"))
        }
        .alert(String(localized: "account.deleteTitle"), isPresented: $showingAccountDeleteDialog, presenting: accountToDelete) { account in
            Button(String(localized: "button.cancel"), role: .cancel) {
                accountToDelete = nil
            }
            Button(String(localized: "account.deleteOnlyAccount"), role: .destructive) {
                HapticManager.warning()

                accountsViewModel.deleteAccount(account)

                // Очистить состояние удаленного счета ПЕРЕД пересчетом
                transactionsViewModel.cleanupDeletedAccount(account.id)

                // Транзакции остаются, accountName сохранен
                // NOTE: Aggregate cache is NOT touched - transactions unchanged, aggregates remain valid
                transactionsViewModel.syncAccountsFrom(accountsViewModel)

                accountToDelete = nil
            }
            Button(String(localized: "account.deleteAccountAndTransactions"), role: .destructive) {
                HapticManager.warning()

                // Route through SSOT: each deletion goes through apply(.deleted) so
                // aggregates, cache, and CoreData persistence are all updated correctly.
                Task {
                    await transactionStore.deleteTransactions(forAccountId: account.id)
                }

                // Transactions already removed via TransactionStore above
                accountsViewModel.deleteAccount(account)

                // Очистить состояние удаленного счета ПЕРЕД пересчетом
                transactionsViewModel.cleanupDeletedAccount(account.id)

                // CRITICAL: Use new method to clear and rebuild aggregate cache
                transactionsViewModel.clearAndRebuildAggregateCache()

                accountToDelete = nil
            }
        } message: { account in
            Text(String(format: String(localized: "account.deleteMessage"), account.name))
        }
    }
}

#Preview("Accounts Management") {
    let coordinator = AppCoordinator()
    NavigationStack {
        AccountsManagementView(
            accountsViewModel: coordinator.accountsViewModel,
            depositsViewModel: coordinator.depositsViewModel,
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel
        )
    }
    .environment(coordinator.transactionStore)
    // Required: the view reads `@Environment(AppCoordinator.self)` and
    // `@Environment(PremiumManager.self)`. A non-optional `@Environment(T.self)` traps
    // when T isn't in the environment, which crashes the preview process.
    .environment(coordinator)
    .environment(PremiumManager.shared)
}

#Preview("Accounts Management - Empty") {
    let coordinator = AppCoordinator()
    return NavigationStack {
        AccountsManagementView(
            accountsViewModel: coordinator.accountsViewModel,
            depositsViewModel: coordinator.depositsViewModel,
            loansViewModel: coordinator.loansViewModel,
            transactionsViewModel: coordinator.transactionsViewModel
        )
    }
    .environment(coordinator.transactionStore)
    .environment(coordinator)
    .environment(PremiumManager.shared)
}

#Preview("Account Row") {
    // Sample accounts with different characteristics
    let sampleAccounts = [
        Account(
            id: "preview-1",
            name: "Kaspi Gold",
            currency: "KZT",
            iconSource: .brandService("kaspi.kz"),
            initialBalance: 500000
        ),
        Account(
            id: "preview-2",
            name: "Main Savings",
            currency: "USD",
            iconSource: .brandService("halykbank.kz"),
            initialBalance: 15000
        ),
        Account(
            id: "preview-3",
            name: "Halyk Deposit",
            currency: "KZT",
            iconSource: .brandService("halykbank.kz"),
            depositInfo: DepositInfo(
                bankName: "Halyk Bank",
                initialPrincipal: Decimal(1000000),
                capitalizationEnabled: true,
                interestRateAnnual: Decimal(12.5),
                interestPostingDay: 15
            ),
            initialBalance: 1000000
        ),
        Account(
            id: "preview-4",
            name: "EUR Account",
            currency: "EUR",
            iconSource: .brandService("alataucitybank.kz"),
            initialBalance: 2500
        ),
        Account(
            id: "preview-5",
            name: "Jusan Deposit",
            currency: "KZT",
            iconSource: .brandService("jusan.kz"),
            depositInfo: DepositInfo(
                bankName: "Jusan Bank",
                initialPrincipal: Decimal(2000000),
                capitalizationEnabled: false,
                interestRateAnnual: Decimal(10.0),
                interestPostingDay: 1
            ),
            initialBalance: 2000000
        )
    ]
    
    let coordinator = AppCoordinator()

    if let balanceCoordinator = coordinator.accountsViewModel.balanceCoordinator {
        List {
            ForEach(sampleAccounts) { account in
                AccountRow(
                    account: account,
                    onEdit: {},
                    balanceCoordinator: balanceCoordinator
                )
            }
        }
        .listStyle(PlainListStyle())
    }
}

