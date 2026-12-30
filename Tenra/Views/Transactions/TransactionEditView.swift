//
//  TransactionEditView.swift
//  Tenra
//
//  Created on 2024
//  Phase 16 (2026-02-17): Refactored to TransactionEditCoordinator pattern.
//  Replaced 12 @State variables with coordinator, added MessageBanner for errors.
//

import SwiftUI

struct TransactionEditView: View {

    // MARK: - Coordinator

    @State private var coordinator: TransactionEditCoordinator
    @State private var calc: CalculatorInputModel
    @FocusState private var descriptionFocused: Bool
    /// "This is a subscription…" (the repeat menu): the picker of the subscription this charge is.
    @State private var showingSubscriptionPicker = false
    /// Set by the picker once linked: the edit screen closes after the picker has (the expense
    /// may have merged into the planned charge and be gone).
    @State private var linkedToSubscription = false

    // MARK: - Environment

    @Environment(\.dismiss) var dismiss

    // MARK: - Initialization

    init(
        transaction: Transaction,
        transactionsViewModel: TransactionsViewModel,
        categoriesViewModel: CategoriesViewModel,
        accountsViewModel: AccountsViewModel,
        transactionStore: TransactionStore,
        accounts: [Account],
        customCategories: [CustomCategory],
        balanceCoordinator: BalanceCoordinator
    ) {
        _coordinator = State(initialValue: TransactionEditCoordinator(
            transaction: transaction,
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            transactionStore: transactionStore
        ))
        self._accounts = accounts
        self._transactionStore = transactionStore
        self._customCategories = customCategories
        self._balanceCoordinator = balanceCoordinator
        // Seed the calculator with the transaction's existing amount so editing starts
        // from the current value.
        _calc = State(initialValue: CalculatorInputModel(
            seed: AmountInputFormatting.bindingString(for: transaction.amount)
        ))
    }

    // MARK: - Stored Properties (passed from parent, used for UI components)

    private let _accounts: [Account]
    private let _transactionStore: TransactionStore

    /// The "≈" line's currency, the way `TransactionEditCoordinator.conversionFields` saves
    /// it: what the target account receives for a transfer, else the account's currency.
    private var equivalentCurrency: String? {
        let form = coordinator.formData
        if coordinator.transaction.type == .internalTransfer {
            return _accounts.first { $0.id == form.selectedTargetAccountId }?.currency
                ?? coordinator.transaction.targetCurrency
        }
        return _accounts.first { $0.id == form.selectedAccountId }?.currency
            ?? coordinator.transaction.currency
    }
    private let _customCategories: [CustomCategory]
    private let _balanceCoordinator: BalanceCoordinator

    // MARK: - Body

    var body: some View {
        @Bindable var bindableCoordinator = coordinator

        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                        // Hero: category icon + name (or transfer icon)
                        HeroSection(
                            icon: heroIconSource,
                            title: heroTitle,
                            iconTint: heroIconTint
                        )

                        // Error banner
                        if let error = coordinator.errorMessage {
                            InlineStatusText(message: error, type: .error)
                                .screenPadding()
                        }

                        // 1. Amount + currency
                        AmountInputView(
                            amount: $bindableCoordinator.formData.amountText,
                            selectedCurrency: $bindableCoordinator.formData.selectedCurrency,
                            errorMessage: nil,
                            baseCurrency: coordinator.transactionsViewModel.appSettings.baseCurrency,
                            accountCurrencies: Set(_accounts.map(\.currency)),
                            appSettings: coordinator.transactionsViewModel.appSettings,
                            equivalentCurrency: equivalentCurrency,
                            calculatorModel: calc,
                            onCalculatorTap: { descriptionFocused = false },
                            currencyPlacement: .trailing
                        )
                        .screenPadding()

                        // 2. Account(s)
                        // Hidden for auto-posted interest accruals — the account is fixed
                        // by the deposit that generated the transaction.
                        if !_accounts.isEmpty, !coordinator.transaction.type.allowsOnlyAmountAndDescription {
                            if coordinator.transaction.type == .internalTransfer {
                                AccountSelectorView(
                                    accounts: _accounts,
                                    selectedAccountId: $bindableCoordinator.formData.selectedAccountId,
                                    balanceCoordinator: _balanceCoordinator
                                )

                                AccountSelectorView(
                                    accounts: _accounts,
                                    selectedAccountId: $bindableCoordinator.formData.selectedTargetAccountId,
                                    balanceCoordinator: _balanceCoordinator
                                )
                                .padding(.top, AppSpacing.md)
                            } else {
                                AccountSelectorView(
                                    accounts: _accounts,
                                    selectedAccountId: $bindableCoordinator.formData.selectedAccountId,
                                    balanceCoordinator: _balanceCoordinator
                                )
                            }
                        }

                        // 3. Category + subcategories.
                        // System transaction types (transfer, loan*, deposit*) have a
                        // fixed technical category — the picker is hidden for them.
                        // Subcategories remain editable for loan/deposit types so users
                        // can still tag the payment (e.g. car-loan-#123, halyk-mortgage).
                        if coordinator.transaction.type.allowsCategoryPicker {
                            CategorySelectorView(
                                categories: coordinator.availableCategories,
                                type: coordinator.transaction.type,
                                customCategories: _customCategories,
                                selectedCategory: Binding(
                                    get: { coordinator.formData.selectedCategory.isEmpty ? nil : coordinator.formData.selectedCategory },
                                    set: { coordinator.formData.selectedCategory = $0 ?? "" }
                                ),
                                emptyStateMessage: String(localized: "transactionForm.noCategories")
                            )
                        }

                        if coordinator.transaction.type.allowsSubcategoryPicker,
                           coordinator.categoryId != nil {
                            SubcategorySelectorView(
                                categoriesViewModel: coordinator.categoriesViewModel,
                                categoryId: coordinator.categoryId,
                                selectedSubcategoryIds: $bindableCoordinator.formData.selectedSubcategoryIds,
                                onSearchTap: {
                                    withAnimation(AppAnimation.snappy) { coordinator.formData.showingSubcategorySearch = true }
                                },
                                onReorderTap: {
                                    coordinator.formData.showingSubcategoryReorder = true
                                }
                            )
                        }

                        // 4. Merchant: a payment entered by hand gets one without a description.
                        if coordinator.transaction.type == .expense || coordinator.transaction.type == .income {
                            TransactionMerchantRow(
                                linkedMerchant: $bindableCoordinator.formData.linkedMerchant,
                                description: coordinator.formData.descriptionText
                            )
                        }

                        // A one-off purchase (the week's review on Analytics): the mark comes off here.
                        if coordinator.transaction.isOneOff {
                            FormSection(footer: String(localized: "analytics.week.note")) {
                                UniversalRow(
                                    String(localized: "transaction.oneOff"),
                                    accessory: .toggle($bindableCoordinator.formData.isOneOff)
                                )
                            }
                            .screenPadding()
                        }

                        // 5. Description
                        FormTextField(
                            text: $bindableCoordinator.formData.descriptionText,
                            placeholder: String(localized: "transactionForm.descriptionPlaceholder"),
                            style: .multiline(min: 2, max: 6),
                            externalFocus: $descriptionFocused
                        )
                        .screenPadding()
                    }
                .animation(AppAnimation.gentleSpring, value: coordinator.errorMessage)
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                toolbarContent
            }
            .sheet(isPresented: $showingSubscriptionPicker, onDismiss: {
                if linkedToSubscription { dismiss() }
            }) {
                SubscriptionChargePickerView(
                    charge: coordinator.transaction,
                    transactionStore: _transactionStore,
                    baseCurrency: _transactionStore.baseCurrency,
                    onLinked: { linkedToSubscription = true }
                )
            }
            .dateButtonsSafeArea(selectedDate: $bindableCoordinator.formData.selectedDate) { date in
                coordinator.formData.selectedDate = date
                coordinator.save { dismiss() }
            }
            .safeAreaInset(edge: .bottom) {
                if !descriptionFocused {
                    CalculatorKeypad(model: calc)
                        .background(AppColors.Background.page)
                }
            }
            .onChange(of: calc.amountText) { _, newValue in
                coordinator.formData.amountText = newValue
            }
            .sheet(isPresented: $bindableCoordinator.formData.showingSubcategorySearch) {
                SubcategorySearchView(
                    categoriesViewModel: coordinator.categoriesViewModel,
                    categoryId: coordinator.categoryId ?? "",
                    selectedSubcategoryIds: $bindableCoordinator.formData.selectedSubcategoryIds
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $bindableCoordinator.formData.showingSubcategoryReorder) {
                if let categoryId = coordinator.categoryId {
                    SubcategoryReorderView(
                        categoriesViewModel: coordinator.categoriesViewModel,
                        categoryId: categoryId
                    )
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                }
            }
            // After a category change: offer the same category to the other
            // transactions of this merchant. The buttons take the proposal from
            // the closure, so the binding clearing it first cannot lose it.
            .alert(
                String(localized: "transaction.applySimilar.title"),
                isPresented: Binding(
                    get: { coordinator.bulkCategoryProposal != nil },
                    set: { if !$0 { coordinator.bulkCategoryProposal = nil } }
                ),
                presenting: coordinator.bulkCategoryProposal
            ) { proposal in
                Button(String(localized: "transaction.applySimilar.apply")) {
                    Task { await coordinator.applyBulkCategory(proposal) }
                }
                Button(String(localized: "transaction.applySimilar.skip"), role: .cancel) {
                    coordinator.finishBulkPrompt()
                }
            } message: { proposal in
                Text(String(
                    format: String(localized: "transaction.applySimilar.message"),
                    proposal.merchant,
                    proposal.transactionIds.count,
                    proposal.newCategory
                ))
            }
            .onChange(of: coordinator.formData.selectedAccountId) { _, _ in
                coordinator.updateCurrencyForSelectedAccount()
            }
        }
        .softScrollEdges()
        .holdsUnsavedChanges(coordinator.hasUnsavedChanges)
    }

    // MARK: - Toolbar

    private var toolbarContent: some ToolbarContent {
        Group {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Image(symbol: "xmark")
                }
                .accessibilityLabel(String(localized: "button.close"))
            }
            if coordinator.transaction.type.allowsRecurring {
                ToolbarItem(placement: .topBarTrailing) {
                    recurringMenuButton
                }
            }
            // The merchant's screen: every payment there. For a remembered Wallet merchant, or
            // one with a logo or a given name (a brand, not a person paid by transfer), a point
            // of a brand, or the merchant an operation entered by hand was linked to.
            if coordinator.transaction.type == .expense || coordinator.transaction.type == .income,
               let screenMerchant = merchantScreen(of: coordinator.transaction) {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        MerchantDetailView(
                            merchant: screenMerchant,
                            transactionsViewModel: coordinator.transactionsViewModel,
                            categoriesViewModel: coordinator.categoriesViewModel,
                            accountsViewModel: coordinator.accountsViewModel
                        )
                    } label: {
                        Image(symbol: "storefront")
                    }
                    .accessibilityLabel(String(localized: "merchant.detail.open"))
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    coordinator.save { dismiss() }
                } label: {
                    Image(symbol: "checkmark")
                }
                .dsButton()
                .disabled(!coordinator.canSave)
                .accessibilityLabel(String(localized: "button.save"))
            }
        }
    }

    /// The merchant whose screen the transaction opens: the one it was linked to by hand, else
    /// its description when that is a merchant worth a screen (`TransactionMerchant`).
    private func merchantScreen(of transaction: Transaction) -> String? {
        TransactionMerchant.merchant(of: transaction)
    }

    private var recurringMenuButton: some View {
        let isActive = coordinator.formData.recurring != .never
        return Menu {
            Button {
                coordinator.formData.recurring = .never
            } label: {
                if coordinator.formData.recurring == .never {
                    Label(String(localized: "recurring.never"), symbol: "checkmark")
                } else {
                    Text(String(localized: "recurring.never"))
                }
            }
            ForEach(RecurringFrequency.allCases, id: \.self) { freq in
                Button {
                    coordinator.formData.recurring = .frequency(freq)
                } label: {
                    if coordinator.formData.recurring == .frequency(freq) {
                        Label(freq.displayName, symbol: "checkmark")
                    } else {
                        Text(freq.displayName)
                    }
                }
            }
            // A charge of a subscription already kept (the bank's notification beside the
            // planned charge): it merges into the planned one (SubscriptionChargeLinker).
            if coordinator.transaction.type == .expense,
               coordinator.transaction.recurringSeriesId == nil,
               !_transactionStore.subscriptions.isEmpty {
                Divider()
                Button {
                    showingSubscriptionPicker = true
                } label: {
                    Label(String(localized: "transaction.linkSubscription"), symbol: "link")
                }
            }
        } label: {
            Image(symbol: "repeat")
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
        }
    }

    // MARK: - Hero Helpers

    /// The technical account this transaction is *attached* to: for `.loanPayment`
    /// the loan account (held in `targetAccountId` after the orientation flip), for
    /// `.deposit*` the deposit account. Used to source the hero icon (bank logo).
    private var systemAccount: Account? {
        switch coordinator.transaction.type {
        case .loanPayment, .loanEarlyRepayment:
            // Post-flip: loan = targetAccountId. Pre-flip rows fall back to accountId
            // until the migration rewrites them — defensive lookup covers both.
            if let targetId = coordinator.transaction.targetAccountId,
               let acc = _accounts.first(where: { $0.id == targetId && $0.isLoan }) {
                return acc
            }
            return _accounts.first { $0.id == coordinator.transaction.accountId && $0.isLoan }
        case .depositTopUp, .depositWithdrawal, .depositInterestAccrual:
            if let primary = _accounts.first(where: { $0.id == coordinator.transaction.accountId && $0.isDeposit }) {
                return primary
            }
            return _accounts.first { $0.id == coordinator.transaction.targetAccountId && $0.isDeposit }
        default:
            return nil
        }
    }

    private var heroCategory: CustomCategory? {
        switch coordinator.transaction.type {
        case .internalTransfer, .loanPayment, .loanEarlyRepayment,
             .depositTopUp, .depositWithdrawal, .depositInterestAccrual:
            return nil
        default:
            return _customCategories.first { $0.name == coordinator.formData.selectedCategory }
        }
    }

    private var heroIconSource: IconSource? {
        switch coordinator.transaction.type {
        case .internalTransfer:
            return .sfSymbol("arrow.left.arrow.right")
        case .loanPayment, .loanEarlyRepayment:
            return systemAccount?.iconSource ?? .sfSymbol("creditcard.fill")
        case .depositTopUp, .depositWithdrawal, .depositInterestAccrual:
            return systemAccount?.iconSource ?? .sfSymbol("banknote.fill")
        default:
            return heroCategory?.iconSource
        }
    }

    private var heroIconTint: IconTint? {
        heroCategory.map { .monochrome($0.color) }
    }

    private var heroTitle: String {
        switch coordinator.transaction.type {
        case .internalTransfer:
            return String(localized: "transaction.type.internalTransfer", defaultValue: "Transfer")
        case .loanPayment:
            return String(localized: "transaction.type.loanPayment", defaultValue: "Платёж по кредиту")
        case .loanEarlyRepayment:
            return String(localized: "transaction.type.loanEarlyRepayment", defaultValue: "Досрочное погашение")
        case .depositTopUp:
            return String(localized: "transaction.type.depositTopUp", defaultValue: "Пополнение депозита")
        case .depositWithdrawal:
            return String(localized: "transaction.type.depositWithdrawal", defaultValue: "Снятие с депозита")
        case .depositInterestAccrual:
            return String(localized: "transaction.type.depositInterestAccrual", defaultValue: "Начисление процентов")
        default:
            return coordinator.formData.selectedCategory
        }
    }
}

// MARK: - Preview

#Preview("Edit Expense") {
    let coordinator = AppCoordinator()
    let mockAccounts = [
        Account(id: "acc-kaspi", name: "Kaspi Gold", currency: "KZT", iconSource: .brandService("kaspi.kz"), initialBalance: 150000),
        Account(id: "acc-halyk", name: "Halyk Bank", currency: "KZT", iconSource: .brandService("halykbank.kz"), initialBalance: 80000)
    ]
    let sampleTransaction = Transaction(
        id: "test",
        date: DateFormatters.dateFormatter.string(from: Date()),
        description: "Обед в кафе",
        amount: 3500,
        currency: "KZT",
        type: .expense,
        category: "Food",
        accountId: "acc-kaspi"
    )
    NavigationStack {
        TransactionEditView(
            transaction: sampleTransaction,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            accounts: mockAccounts,
            customCategories: coordinator.categoriesViewModel.customCategories,
            balanceCoordinator: coordinator.balanceCoordinator
        )
    }
    .environment(coordinator.transactionStore)
}

#Preview("Edit Income") {
    let coordinator = AppCoordinator()
    let mockAccounts = [
        Account(id: "acc-halyk", name: "Halyk Bank", currency: "KZT", iconSource: .brandService("halykbank.kz"), initialBalance: 500000)
    ]
    let sampleTransaction = Transaction(
        id: "test-income",
        date: DateFormatters.dateFormatter.string(from: Date()),
        description: "Зарплата",
        amount: 450000,
        currency: "KZT",
        type: .income,
        category: "Salary",
        accountId: "acc-halyk"
    )
    NavigationStack {
        TransactionEditView(
            transaction: sampleTransaction,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            accounts: mockAccounts,
            customCategories: coordinator.categoriesViewModel.customCategories,
            balanceCoordinator: coordinator.balanceCoordinator
        )
    }
    .environment(coordinator.transactionStore)
}
