//
//  AccountActionView.swift
//  Tenra
//

import SwiftUI

struct AccountActionView: View {
    let transactionsViewModel: TransactionsViewModel
    let accountsViewModel: AccountsViewModel
    let categoriesViewModel: CategoriesViewModel
    @Environment(TransactionStore.self) private var transactionStore
    @Environment(AppCoordinator.self) private var appCoordinator
    let account: Account
    let namespace: Namespace.ID
    @Environment(\.dismiss) var dismiss
    @Environment(TimeFilterManager.self) private var timeFilterManager
    @State private var viewModel: AccountActionViewModel
    @State private var showingAccountHistory = false
    @State private var calc = CalculatorInputModel()
    @State private var showingSubcategorySearch = false
    @State private var showingAddIncomeCategory = false
    /// The end of the transfer whose account is being picked.
    @State private var pickingEnd: AccountActionViewModel.TransferEnd?
    @Environment(\.amountsHidden) private var amountsHidden
    @FocusState private var descriptionFocused: Bool

    init(
        transactionsViewModel: TransactionsViewModel,
        accountsViewModel: AccountsViewModel,
        account: Account,
        namespace: Namespace.ID,
        categoriesViewModel: CategoriesViewModel,
        defaultAction: AccountActionViewModel.ActionType? = nil
    ) {
        self.transactionsViewModel = transactionsViewModel
        self.accountsViewModel = accountsViewModel
        self.account = account
        self.namespace = namespace
        self.categoriesViewModel = categoriesViewModel
        _viewModel = State(initialValue: AccountActionViewModel(
            account: account,
            accountsViewModel: accountsViewModel,
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            defaultAction: defaultAction
        ))
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                Color.clear
                    .frame(height: 0)
                    .glassEffectID("account-card-\(account.id)", in: namespace)

                switch viewModel.selectedAction {
                case .transfer:
                    transferRoute
                case .income:
                    categorySection
                    subcategorySection
                    toSection
                }

                AmountInputView(
                    amount: $viewModel.amountText,
                    selectedCurrency: $viewModel.selectedCurrency,
                    errorMessage: viewModel.showingError ? viewModel.errorMessage : nil,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency,
                    accountCurrencies: Set(accountsViewModel.accounts.map(\.currency)),
                    appSettings: transactionsViewModel.appSettings,
                    // The account credited: a top-up's account, a transfer's target.
                    equivalentCurrency: accountsViewModel.accounts
                        .first { $0.id == viewModel.selectedTargetAccountId }?.currency,
                    calculatorModel: calc,
                    onCalculatorTap: { descriptionFocused = false }
                )

                if viewModel.selectedAction == .transfer {
                    transferHints
                }

                FormTextField(
                    text: $viewModel.descriptionText,
                    placeholder: String(localized: "transactionForm.descriptionPlaceholder"),
                    style: .multiline(min: 2, max: 6),
                    externalFocus: $descriptionFocused
                )
                .screenPadding()
            }
        }
        // Named: built with Xcode 27 the edge as it comes is hard (DesignKit 5.1.0).
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .top) { topBar }
        .navigationTitle(viewModel.navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .dateButtonsSafeArea(selectedDate: $viewModel.selectedDate, onSave: { date in
            Task { await viewModel.saveTransaction(date: date, transactionStore: transactionStore) }
        })
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            if !descriptionFocused {
                CalculatorKeypad(model: calc)
                    .background(AppColors.Background.page)
            }
        }
        .onChange(of: calc.amountText) { _, newValue in
            viewModel.amountText = newValue
        }
        .sheet(isPresented: $showingSubcategorySearch) {
            if let categoryId = viewModel.selectedCategoryId {
                SubcategorySearchView(
                    categoriesViewModel: categoriesViewModel,
                    categoryId: categoryId,
                    selectedSubcategoryIds: $viewModel.selectedSubcategoryIds
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $pickingEnd) { end in
            TransferAccountPickerView(
                end: end,
                accounts: viewModel.pickableAccounts(for: end),
                selectedAccountId: end == .source ? viewModel.selectedSourceAccountId : viewModel.selectedTargetAccountId,
                balanceCoordinator: accountsViewModel.balanceCoordinator,
                onSelect: { viewModel.pick($0.id, for: end) }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingAddIncomeCategory) {
            CategoryEditView(
                categoriesViewModel: categoriesViewModel,
                transactionsViewModel: transactionsViewModel,
                category: nil,
                type: .income,
                onSave: { category in
                    HapticManager.success()
                    categoriesViewModel.addCategory(category)
                    transactionsViewModel.invalidateCaches()
                    viewModel.selectedCategory = category.name
                    viewModel.handleCategorySelectionChange()
                    showingAddIncomeCategory = false
                },
                onCancel: { showingAddIncomeCategory = false }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingAccountHistory) {
            NavigationStack {
                HistoryView(
                    transactionsViewModel: transactionsViewModel,
                    accountsViewModel: accountsViewModel,
                    categoriesViewModel: categoriesViewModel,
                    paginationController: appCoordinator.transactionPaginationController,
                    initialAccountId: account.id
                )
                    .environment(timeFilterManager)
            }
            .softScrollEdges()
        }
        .onChange(of: viewModel.shouldDismiss) { _, should in
            if should { dismiss() }
        }
        .alert(String(localized: "common.error"), isPresented: $viewModel.showingError) {
            Button(String(localized: "button.ok"), role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }

    // MARK: - Sections

    /// The transfer's two accounts: a tap on one picks another, the button between them turns
    /// the transfer around.
    private var transferRoute: some View {
        TransferRoute(
            from: endpoint(viewModel.selectedSourceAccountId),
            to: endpoint(viewModel.selectedTargetAccountId),
            onSwap: viewModel.selectedTargetAccountId == nil ? nil : { viewModel.swapTransferEnds() },
            onSelectFrom: { pickingEnd = .source },
            onSelectTo: { pickingEnd = .target }
        )
        .screenPadding()
    }

    private func endpoint(_ accountId: String?) -> TransferRoute.Endpoint {
        guard let account = accountsViewModel.accounts.first(where: { $0.id == accountId }) else {
            return .init(title: String(localized: "transfer.chooseAccount"), iconSource: .sfSymbol("creditcard.fill"))
        }
        return .init(
            title: account.name,
            iconSource: account.iconSource ?? .sfSymbol("creditcard.fill"),
            amount: balance(of: account),
            currency: account.currency
        )
    }

    private func balance(of account: Account) -> Double {
        accountsViewModel.balanceCoordinator?.balances[account.id] ?? 0
    }

    /// Under the amount: what the source account is left with, and the ready amounts.
    @ViewBuilder
    private var transferHints: some View {
        if let source = accountsViewModel.accounts.first(where: { $0.id == viewModel.selectedSourceAccountId }) {
            let balance = balance(of: source)
            // "All" is the balance, so only while the amount is typed in the account's currency.
            let all: Double? = viewModel.selectedCurrency == source.currency && balance > 0 ? balance : nil
            VStack(spacing: AppSpacing.md) {
                if let remaining = viewModel.remainingBalance(from: balance) {
                    Text(String(
                        format: String(localized: "transfer.remaining"),
                        source.name,
                        amountsHidden
                            ? Formatting.hiddenAmount(currency: source.currency)
                            : Formatting.formatCurrencySmart(remaining, currency: source.currency)
                    ))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(remaining < 0 ? AppColors.Text.warning : AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
                }
                QuickAmountChips(
                    TransferQuickAmounts.amounts(in: viewModel.selectedCurrency, upTo: all),
                    currency: viewModel.selectedCurrency,
                    maximum: all,
                    selection: viewModel.amountValue
                ) { amount in
                    descriptionFocused = false
                    calc.seed(String(format: "%.2f", amount))
                }
            }
            .screenPadding()
        }
    }

    /// A top-up's income category.
    @ViewBuilder
    private var categorySection: some View {
        @Bindable var viewModel = viewModel
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "transactionForm.fromHeader"))
                .screenPadding()

            CategoryCardSelectorView(
                categories: viewModel.incomeCategories,
                type: .income,
                customCategories: transactionsViewModel.customCategories,
                selectedCategory: $viewModel.selectedCategory,
                onSelectionChange: { _ in
                    viewModel.handleCategorySelectionChange()
                },
                emptyStateMessage: String(localized: "transactionForm.noCategories"),
                emptyStateAction: { showingAddIncomeCategory = true },
                emptyStateActionTitle: String(localized: "transactionForm.addIncomeCategory")
            )
        }
    }

    /// Subcategory tags for a top-up, shown right under the income category carousel
    /// (same component and behavior as the main add-transaction form). Hidden for
    /// transfers and until a category is picked — subcategories are per category.
    @ViewBuilder
    private var subcategorySection: some View {
        @Bindable var viewModel = viewModel
        if viewModel.selectedCategoryId != nil {
            SubcategorySelectorView(
                categoriesViewModel: categoriesViewModel,
                categoryId: viewModel.selectedCategoryId,
                selectedSubcategoryIds: $viewModel.selectedSubcategoryIds,
                onSearchTap: { showingSubcategorySearch = true }
            )
        }
    }

    @ViewBuilder
    private var toSection: some View {
        @Bindable var viewModel = viewModel
        if let coordinator = accountsViewModel.balanceCoordinator {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "transactionForm.toHeader"))
                    .screenPadding()

                AccountSelectorView(
                    accounts: viewModel.availableTargetAccounts,
                    selectedAccountId: $viewModel.selectedTargetAccountId,
                    onSelectionChange: { _ in
                        viewModel.handleTargetSelectionChange()
                    },
                    emptyStateMessage: String(localized: "transactionForm.noAccountsForTransfer"),
                    balanceCoordinator: coordinator
                )
            }
        }
    }

    // MARK: - Top bar / Toolbar

    private var topBar: some View {
        @Bindable var viewModel = viewModel
        return SegmentedPicker(
            title: String(localized: "common.type"),
            selection: $viewModel.selectedAction,
            options: [
                (label: String(localized: "transactionForm.transfer"), value: AccountActionViewModel.ActionType.transfer),
                (label: String(localized: "transactionForm.topUp"), value: AccountActionViewModel.ActionType.income)
            ]
        )
        .screenPadding()
        .padding(.vertical, AppSpacing.md)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: {
                showingAccountHistory = true
            }) {
                Image(symbol: "clock.arrow.circlepath")
            }
        }
    }
}

#Preview {
    @Previewable @Namespace var ns
    let coordinator = AppCoordinator()
    return NavigationStack {
        AccountActionView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            account: Account(name: "Main", currency: "USD", iconSource: nil, initialBalance: 1000),
            namespace: ns,
            categoriesViewModel: coordinator.categoriesViewModel
        )
    }
    .environment(coordinator)
    .environment(coordinator.transactionStore)
    .environment(TimeFilterManager())
}
