//
//  TransactionAddModal.swift
//  Tenra
//
//  Modal form for adding a transaction from the category picker grid.
//  Refactored to use TransactionAddCoordinator for business logic.
//

import SwiftUI

struct TransactionAddModal: View {

    // MARK: - Coordinator

    @State private var coordinator: TransactionAddCoordinator

    // MARK: - Environment

    @Environment(AppCoordinator.self) private var appCoordinator
    @Environment(TimeFilterManager.self) private var timeFilterManager
    /// Optional so the standalone #Previews (which don't inject it) don't crash.
    @Environment(TabBarVisibility.self) private var tabBarVisibility: TabBarVisibility?

    // MARK: - State

    @State private var validationError: String?
    @State private var isSaving = false
    /// Drives the in-app calculator keypad. The expense-by-category form enters amounts
    /// with the calculator instead of the system keyboard (no keyboard-raise animation).
    @State private var calc = CalculatorInputModel()
    /// Focus of the description field. While it's focused the system keyboard is up and the
    /// calculator keypad is hidden — only one keyboard is shown at a time.
    @FocusState private var descriptionFocused: Bool
    @State private var showingSubcategorySearch = false
    @State private var showingSubcategoryReorder = false
    @State private var showingCategoryHistory = false
    /// The one-time hint on the save buttons (`FeatureTourState.Hint.addFormSave`).
    @State private var saveHint: FeatureTourState.Hint?
    /// The form's steps already counted (`entry_form`): each once per form.
    @State private var usageOpened = false
    @State private var usageTyped = false
    @State private var usageSaved = false

    @Namespace private var historyNamespace

    // MARK: - Callbacks

    let onDismiss: () -> Void
    /// Where the form was opened from, for PostHog's `entry_source`.
    private let usageSource: UsageEntrySource

    // MARK: - Initialization

    init(
        category: String,
        type: TransactionType,
        currency: String,
        accounts: [Account],
        transactionsViewModel: TransactionsViewModel,
        categoriesViewModel: CategoriesViewModel,
        accountsViewModel: AccountsViewModel,
        transactionStore: TransactionStore,
        subcategoryIds: Set<String> = [],
        prefill: Prefill? = nil,
        usageSource: UsageEntrySource = .grid,
        onDismiss: @escaping () -> Void
    ) {
        self.usageSource = usageSource
        _coordinator = State(initialValue: TransactionAddCoordinator(
            category: category,
            type: type,
            currency: currency,
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            transactionStore: transactionStore,
            subcategoryIds: subcategoryIds,
            prefill: prefill
        ))
        if let prefill {
            _calc = State(initialValue: CalculatorInputModel(seed: AmountInputFormatting.bindingString(for: prefill.amount)))
        }
        self.onDismiss = onDismiss
    }

    /// The form filled in up front (an asset's sale money): the amount in `currency`, which an
    /// account in another currency converts, the day and the description.
    struct Prefill: Hashable {
        var amount: Double
        var date: Date
        var description: String
    }

    // MARK: - Body

    var body: some View {
        @Bindable var bindableCoordinator = coordinator

        // No NavigationStack here — this view is pushed as a navigationDestination
        // from TransactionCategoryPickerView (and inherits the surrounding stack).
        VStack(spacing: 0) {
            formContent
                .sheet(isPresented: $showingSubcategorySearch) {
                    subcategorySearchSheet
                }
                .sheet(isPresented: $showingSubcategoryReorder) {
                    if let categoryId {
                        SubcategoryReorderView(
                            categoriesViewModel: coordinator.categoriesViewModel,
                            categoryId: categoryId
                        )
                        .presentationDetents([.medium])
                        .presentationDragIndicator(.visible)
                    }
                }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        // Keep the per-destination hide (guarantees the bar is gone while the
        // keypad occupies the bottom) AND drive the stable TabView-owned flag so
        // restoration on pop isn't tied to this view's safe-area teardown.
        .toolbar(.hidden, for: .tabBar)
        // The account cards, the chips and the keypad are all swiped or tapped fast: a miss goes
        // nowhere, and with something typed even the way back asks.
        .confirmsUnsavedChanges(coordinator.hasUnsavedInput)
        .backSwipeFromEdge()
        .onAppear {
            tabBarVisibility?.isHidden = true
            if !usageOpened {
                usageOpened = true
                countForm(.opened)
            }
        }
        .onDisappear {
            tabBarVisibility?.isHidden = false
            saveHint = nil
            // Left without saving; a pushed category history is not leaving.
            if !usageSaved, !showingCategoryHistory { countForm(.closed) }
        }
        .toolbar {
            toolbarContent
        }
        .dateButtonsSafeArea(
            selectedDate: $bindableCoordinator.formData.selectedDate,
            isDisabled: isSaving,
            spotlightAnchor: FeatureTourState.Hint.addFormSave,
            onSave: { date in
                saveHint = nil
                coordinator.formData.selectedDate = date
                Task { await saveTransaction() }
            }
        )
        .safeAreaInset(edge: .bottom) {
            // Calculator keypad sits at the very bottom (where the system keyboard used to
            // be); the date/save buttons float just above it. Hidden while the description
            // field is focused so its system keyboard takes the bottom instead.
            if !descriptionFocused {
                CalculatorKeypad(model: calc)
                    .background(AppColors.Background.page)
            }
        }
        .onChange(of: calc.amountText) { _, newValue in
            // Mirror the evaluated amount into the form so validation / save / currency
            // conversion keep working off the existing `formData.amountText`.
            coordinator.formData.amountText = newValue
            if !usageTyped, !newValue.isEmpty {
                usageTyped = true
                countForm(.typed)
            }
        }
        // The buttons lit, the rest dimmed, once; a tap on a button saves as usual, a tap
        // elsewhere lifts it. After the keypad's last change, so it never takes a digit's tap.
        .spotlight($saveHint, message: { _ in String(localized: "transaction.hint.save") })
        .usageHint(saveHint)
        .task(id: calc.amountText) { await showSaveHintIfNeeded() }
        .overlay(overlayContent)
        .navigationDestination(isPresented: $showingCategoryHistory) {
            categoryHistoryDestination
        }
        .onChange(of: coordinator.formData.accountId) { _, _ in
            coordinator.updateCurrencyForSelectedAccount()
        }
        .task {
            // SwiftUI's .task{} automatically handles lifecycle
            if coordinator.formData.accountId == nil {
                coordinator.formData.accountId = await coordinator.suggestedAccountId()
                coordinator.updateCurrencyForSelectedAccount()
            } else {
                coordinator.updateCurrencyForSelectedAccount()
            }
        }
    }

    // MARK: - Form Content

    private var formContent: some View {
        @Bindable var bindableCoordinator = coordinator

        return ScrollView {
            VStack(spacing: AppSpacing.lg) {
                HeroSection(
                    icon: categoryData?.iconSource,
                    title: coordinator.formData.category,
                    iconTint: categoryData.map { .monochrome($0.color) }
                )

                AmountInputView(
                    amount: $bindableCoordinator.formData.amountText,
                    selectedCurrency: $bindableCoordinator.formData.currency,
                    errorMessage: validationError,
                    baseCurrency: coordinator.transactionsViewModel.appSettings.baseCurrency,
                    accountCurrencies: Set(coordinator.accountsViewModel.accounts.map(\.currency)),
                    appSettings: coordinator.transactionsViewModel.appSettings,
                    equivalentCurrency: coordinator.accountsViewModel.accounts
                        .first { $0.id == coordinator.formData.accountId }?.currency,
                    calculatorModel: calc,
                    onCalculatorTap: { descriptionFocused = false },
                    onAmountChange: { _ in
                        validationError = nil
                    }
                )

                if !coordinator.rankedAccounts().isEmpty {
                    AccountSelectorView(
                        accounts: coordinator.rankedAccounts(),
                        // ✅ PERFORMANCE FIX: Simple binding - no heavy computation in get
                        // Suggested account is set asynchronously in onAppear
                        selectedAccountId: $bindableCoordinator.formData.accountId,
                        balanceCoordinator: coordinator.accountsViewModel.balanceCoordinator!
                    )
                }

                // What the chosen account will hold once this is saved: the digits roll and
                // flash as the amount is typed (DesignKit's LiveAmountText).
                if let after = balanceAfter {
                    InfoRowLayout(label: String(localized: "quickAdd.balanceAfter")) {
                        LiveAmountText(amount: after.amount, currency: after.currency, rollsUpOnAppear: false)
                    }
                    .screenPadding()
                }

                if categoryId != nil {
                    SubcategorySelectorView(
                        categoriesViewModel: coordinator.categoriesViewModel,
                        categoryId: categoryId,
                        selectedSubcategoryIds: $bindableCoordinator.formData.subcategoryIds,
                        onSearchTap: {
                            showingSubcategorySearch = true
                        },
                        onReorderTap: {
                            showingSubcategoryReorder = true
                        }
                    )
                }

                // A payment entered by hand gets its merchant without a description.
                if coordinator.formData.type == .expense || coordinator.formData.type == .income {
                    TransactionMerchantRow(
                        linkedMerchant: $bindableCoordinator.formData.linkedMerchant,
                        description: coordinator.formData.description
                    )
                }

                FormTextField(
                    text: $bindableCoordinator.formData.description,
                    placeholder: String(localized: "quickAdd.descriptionPlaceholder"),
                    style: .multiline(min: 2, max: 6),
                    externalFocus: $descriptionFocused
                )
                .screenPadding()
            }
        }
    }

    /// The chosen account's balance once this income or expense is saved, in the account's
    /// currency (an amount in another currency converted at the cached rate). Nil without an
    /// account, an amount or a rate, and for a future date, which leaves the balance as it is
    /// until that day.
    private var balanceAfter: (amount: Double, currency: String)? {
        let form = coordinator.formData
        guard let accountId = form.accountId,
              let account = coordinator.accountsViewModel.accounts.first(where: { $0.id == accountId }),
              let balance = coordinator.accountsViewModel.balanceCoordinator?.balances[accountId],
              let amount = form.amountDouble, amount > 0,
              Calendar.current.startOfDay(for: form.selectedDate) <= Calendar.current.startOfDay(for: .now)
        else { return nil }
        let inAccountCurrency: Double
        if form.currency == account.currency {
            inAccountCurrency = amount
        } else if let converted = CurrencyConverter.convertSync(amount: amount, from: form.currency, to: account.currency) {
            inAccountCurrency = converted
        } else {
            return nil
        }
        switch form.type {
        case .expense: return (balance - inAccountCurrency, account.currency)
        case .income: return (balance + inAccountCurrency, account.currency)
        default: return nil
        }
    }

    // MARK: - Toolbar

    private var toolbarContent: some ToolbarContent {
        Group {
            ToolbarItem(placement: .topBarTrailing) {
                recurringMenuButton
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    showingCategoryHistory = true
                }) {
                    Image(symbol: "clock.arrow.circlepath")
                }
                .accessibilityLabel(String(localized: "accessibility.transaction.history"))
                .matchedTransitionSource(id: "history", in: historyNamespace)
            }
        }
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
        } label: {
            Image(symbol: "repeat")
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
        }
    }

    // MARK: - Overlay

    private var overlayContent: some View {
        Group {
            if isSaving {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
                    .scaleEffect(1.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
                    .accessibilityLabel(String(localized: "progress.saving"))
            }
        }
    }

    // MARK: - Sheets

    private var subcategorySearchSheet: some View {
        @Bindable var bindableCoordinator = coordinator

        return SubcategorySearchView(
            categoriesViewModel: coordinator.categoriesViewModel,
            categoryId: categoryId ?? "",
            selectedSubcategoryIds: $bindableCoordinator.formData.subcategoryIds
        )
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var categoryHistoryDestination: some View {
        HistoryView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            paginationController: appCoordinator.transactionPaginationController,
            initialCategory: coordinator.formData.category
        )
        .environment(timeFilterManager)
        .navigationTransition(.zoom(sourceID: "history", in: historyNamespace))
    }

    // MARK: - Private Methods

    private var categoryData: CustomCategory? {
        coordinator.categoriesViewModel.customCategories.first {
            $0.name == coordinator.formData.category
        }
    }

    private var categoryId: String? {
        categoryData?.id
    }

    /// A newcomer's first amount: after a pause in typing, the save buttons in a spotlight,
    /// once ("Вчера / Сегодня / Дата" read as a date picker). Someone with a history is only
    /// marked as having seen it.
    private func showSaveHintIfNeeded() async {
        guard !FeatureTourState.hasSeen(.addFormSave) else { return }
        let hasTransactions = appCoordinator.transactionStore.transactionsCount > 0
        guard !hasTransactions else {
            FeatureTourState.markSeen(.addFormSave)
            return
        }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled, !isSaving,
              FeatureTourState.shouldShowSaveHint(
                  amount: calc.displayResult, hasTransactions: hasTransactions, seen: false
              ) else { return }
        FeatureTourState.markSeen(.addFormSave)
        saveHint = .addFormSave
    }

    private func countForm(_ step: UsageEntryFormStep) {
        UsageEvents.shared.count(.entryForm(step), posthog: ["entry_source": usageSource.rawValue])
    }

    private func saveTransaction() async {
        isSaving = true
        validationError = nil

        // The record this save makes is the add form's (`entry_method`).
        UsageEvents.shared.expectEntry(.form)
        let result = await coordinator.save()

        isSaving = false

        if result.isValid {
            usageSaved = true
            countForm(.saved)
            HapticManager.success()
            // The sheet closes: VoiceOver hears that it was saved (DesignKit's AccessibilityAnnouncer).
            AccessibilityAnnouncer.announce(String(localized: "common.saved"))
            onDismiss()
        } else {
            validationError = result.errors.first?.localizedDescription
            HapticManager.error()
            countForm(.invalid)
        }
    }
}

// MARK: - Preview

#Preview("Expense - Food") {
    let coordinator = AppCoordinator()
    NavigationStack {
        TransactionAddModal(
            category: "Food",
            type: .expense,
            currency: coordinator.transactionsViewModel.appSettings.baseCurrency,
            accounts: coordinator.accountsViewModel.accounts,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            onDismiss: {}
        )
    }
    .environment(coordinator)
    .environment(TimeFilterManager())
}

#Preview("Income - Salary") {
    let coordinator = AppCoordinator()
    NavigationStack {
        TransactionAddModal(
            category: "Salary",
            type: .income,
            currency: coordinator.transactionsViewModel.appSettings.baseCurrency,
            accounts: coordinator.accountsViewModel.accounts,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            transactionStore: coordinator.transactionStore,
            onDismiss: {}
        )
    }
    .environment(coordinator)
    .environment(TimeFilterManager())
}
