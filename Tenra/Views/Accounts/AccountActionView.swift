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
    /// The form is a sheet of its own (a deposit's), not a pushed screen: it has a cross.
    private let isSheet: Bool
    @Environment(\.dismiss) var dismiss
    @Environment(TimeFilterManager.self) private var timeFilterManager
    @State private var viewModel: AccountActionViewModel
    @State private var showingAccountHistory = false
    @State private var calc: CalculatorInputModel
    @State private var showingSubcategorySearch = false
    @State private var showingAddIncomeCategory = false
    /// The screen's whole height, the safe areas included: on a shorter iPhone the form is set
    /// closer and the keys lower, so the date buttons don't cover the description.
    @State private var screenHeight: CGFloat = 0
    /// The screen's width: the switch in the navigation bar takes what the buttons beside it leave.
    @State private var screenWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var descriptionFocused: Bool
    /// The cross was tapped: the form closes, or asks first with something typed.
    @State private var isClosing = false

    /// - Parameter viewModel: A form already filled in (its amount goes to the keypad); by default
    ///   an empty one for `account`.
    init(
        transactionsViewModel: TransactionsViewModel,
        accountsViewModel: AccountsViewModel,
        account: Account,
        namespace: Namespace.ID,
        categoriesViewModel: CategoriesViewModel,
        defaultAction: AccountActionViewModel.ActionType? = nil,
        viewModel: AccountActionViewModel? = nil,
        isSheet: Bool = false
    ) {
        self.isSheet = isSheet
        self.transactionsViewModel = transactionsViewModel
        self.accountsViewModel = accountsViewModel
        self.account = account
        self.namespace = namespace
        self.categoriesViewModel = categoriesViewModel
        let viewModel = viewModel ?? AccountActionViewModel(
            account: account,
            accountsViewModel: accountsViewModel,
            transactionsViewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            defaultAction: defaultAction
        )
        _viewModel = State(initialValue: viewModel)
        _calc = State(initialValue: CalculatorInputModel(seed: viewModel.amountText))
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        ScrollViewReader { scroll in
            form
                .onChange(of: calc.amountText) { _, newValue in
                    viewModel.amountText = newValue
                    // Where the form is taller than what the keypad leaves (a small iPhone, large text),
                    // the amount being typed comes into view; one already in view does not move.
                    withAnimation(AppAnimation.contentSpring) { scroll.scrollTo(Self.amountID) }
                }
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
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "button.close"), symbol: "xmark") { showingAccountHistory = false }
                        }
                    }
            }
            .softScrollEdges()
        }
        // The accounts, the categories and the keypad are swiped and tapped fast: a miss goes
        // nowhere, and with something typed even the way back asks.
        .confirmsUnsavedChanges(viewModel.hasUnsavedInput, request: $isClosing)
        .backSwipeFromEdge()
        .onChange(of: viewModel.shouldDismiss) { _, should in
            if should { dismiss() }
        }
        .alert(String(localized: "common.error"), isPresented: $viewModel.showingError) {
            Button(String(localized: "button.ok"), role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage)
        }
    }

    private var form: some View {
        @Bindable var viewModel = viewModel
        return ScrollView {
            VStack(spacing: AppSpacing.sm) {
                VStack(spacing: isTight ? AppSpacing.sm : AppSpacing.lg) {
                    fromSection
                    subcategorySection
                    toSection
                }
                .padding(.top, isTight ? 0 : AppSpacing.sm)

                AmountInputView(
                    amount: $viewModel.amountText,
                    selectedCurrency: $viewModel.selectedCurrency,
                    errorMessage: viewModel.showingError ? viewModel.errorMessage : nil,
                    baseCurrency: transactionsViewModel.appSettings.baseCurrency,
                    accountCurrencies: Set(accountsViewModel.accounts.map(\.currency)),
                    appSettings: transactionsViewModel.appSettings,
                    equivalentCurrency: viewModel.equivalentCurrency,
                    calculatorModel: calc,
                    onCalculatorTap: { descriptionFocused = false },
                    // Beside the amount: under it the chip pushed the description below the date buttons.
                    currencyPlacement: .trailing
                )
                .screenPadding()
                .id(Self.amountID)

                FormTextField(
                    text: $viewModel.descriptionText,
                    placeholder: String(localized: "transactionForm.descriptionPlaceholder"),
                    style: .multiline(min: 1, max: 6),
                    externalFocus: $descriptionFocused
                )
                .screenPadding()
            }
            .background(alignment: .top) {
                Color.clear
                    .frame(height: 0)
                    .glassEffectID("account-card-\(account.id)", in: namespace)
            }
        }
        // Named: built with Xcode 27 the edge as it comes is hard (DesignKit 5.1.0).
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(viewModel.navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .toolbar(.hidden, for: .tabBar)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { screenWidth = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) { entryBar }
        .onGeometryChange(for: CGFloat.self) { proxy in
            // The keyboard counts as a safe area, so the sum stays the screen's height with it up.
            proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
        } action: { screenHeight = $0 }
    }

    // MARK: - Sections

    /// Below this height (every iPhone but the Pro Max) the form is compact.
    private static let roomyHeight: CGFloat = 940

    private var isCompact: Bool { screenHeight > 0 && screenHeight < Self.roomyHeight }

    /// The sections closer together: on a shorter iPhone, and in a top-up, which has a row of
    /// subcategories more.
    private var isTight: Bool { isCompact || viewModel.selectedAction == .income }

    private static let amountID = "amount"

    /// A long account name on one line: on two it makes every card of its carousel's row taller, and
    /// pushes the description under the date buttons.
    private var nameLines: Int { dynamicTypeSize.isAccessibilitySize ? 2 : 1 }

    /// Where the money comes from: an account for a transfer, an income category for a top-up.
    @ViewBuilder
    private var fromSection: some View {
        @Bindable var viewModel = viewModel
        VStack(alignment: .leading, spacing: isCompact ? AppSpacing.sm : AppSpacing.md) {
            SectionHeader(String(localized: "transactionForm.fromHeader"))
                .screenPadding()

            switch viewModel.selectedAction {
            case .transfer:
                if let coordinator = accountsViewModel.balanceCoordinator {
                    AccountSelectorView(
                        accounts: viewModel.availableSourceAccounts,
                        selectedAccountId: $viewModel.selectedSourceAccountId,
                        onSelectionChange: { _ in
                            viewModel.handleSourceSelectionChange()
                        },
                        emptyStateMessage: String(localized: "transactionForm.noAccountsForTransfer"),
                        balanceCoordinator: coordinator,
                        newBalance: { viewModel.balanceAfter(.source, of: $0, from: $1) }
                    )
                    .lineLimit(nameLines)
                }
            case .income:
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
            VStack(alignment: .leading, spacing: isCompact ? AppSpacing.sm : AppSpacing.md) {
                SectionHeader(String(localized: "transactionForm.toHeader"))
                    .screenPadding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Between the cards, in the middle; over the header, not in it: 40 pt round, it
                    // would push the cards apart.
                    .overlay {
                        if viewModel.canSwapTransferEnds {
                            TransferSwapButton { viewModel.swapTransferEnds() }
                        }
                    }

                AccountSelectorView(
                    accounts: viewModel.availableTargetAccounts,
                    selectedAccountId: $viewModel.selectedTargetAccountId,
                    onSelectionChange: { _ in
                        viewModel.handleTargetSelectionChange()
                    },
                    emptyStateMessage: String(localized: "transactionForm.noAccountsForTransfer"),
                    balanceCoordinator: coordinator,
                    newBalance: { viewModel.balanceAfter(.target, of: $0, from: $1) }
                )
                .lineLimit(nameLines)
            }
        }
    }

    // MARK: - Dates and keypad

    /// The date buttons and the keypad on the page's own colour, so nothing shows through the
    /// buttons: what does not fit above them scrolls out under a short fade.
    private var entryBar: some View {
        @Bindable var viewModel = viewModel
        return VStack(spacing: 0) {
            DateButtons(selectedDate: $viewModel.selectedDate) { date in
                Task { await viewModel.saveTransaction(date: date, transactionStore: transactionStore) }
            }
            // At large text "Сегодня" broke into two lines.
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if !descriptionFocused {
                CalculatorKeypad(model: calc, size: isCompact ? .compact : .regular)
            }
        }
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [AppColors.Background.page.opacity(0), AppColors.Background.page],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: AppSpacing.md)
                AppColors.Background.page
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: - Toolbar

    /// Transfer or top-up, in the title's place (the owner's choice, 2026-12-29).
    private var actionPicker: some View {
        @Bindable var viewModel = viewModel
        return SegmentedPicker(
            title: String(localized: "common.type"),
            selection: $viewModel.selectedAction,
            options: [
                (label: String(localized: "transactionForm.transfer"), value: AccountActionViewModel.ActionType.transfer),
                (label: String(localized: "transactionForm.topUp"), value: AccountActionViewModel.ActionType.income)
            ]
        )
        // As wide as the bar's buttons leave it: by itself it is only as wide as its labels.
        .frame(width: screenWidth > 0 ? screenWidth - 2 * Self.barButtonRoom : nil)
    }

    /// A 44 pt button at the bar's edge, with its margin and the gap after it.
    private static let barButtonRoom: CGFloat = AppSpacing.lg + AppIconSize.Tile.sm + AppSpacing.sm

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if isSheet {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "button.close"), symbol: "xmark") { isClosing = true }
            }
        }
        ToolbarItem(placement: .principal) { actionPicker }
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
