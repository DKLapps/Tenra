//
//  EntityDetailScaffold.swift
//  Tenra
//
//  Common container for Subscription / Account / Category / Deposit / Loan detail screens.
//  Layout: Hero -> Actions -> Info rows -> Custom sections -> History.
//  Caller provides the hero, custom sections, and toolbar menu content via @ViewBuilder slots.
//

import SwiftUI

struct EntityDetailScaffold<Hero: View, CustomSections: View, MenuContent: View, HistoryOverlay: View>: View {
    let hero: Hero
    let primaryAction: ActionConfig?
    let secondaryAction: ActionConfig?
    /// A third action, for the screens that have one (an account's top-up).
    let tertiaryAction: ActionConfig?
    let infoRows: [InfoRowConfig]
    let customSections: CustomSections
    let transactions: [Transaction]
    let historyCurrency: String?
    /// When non-nil, the history day-section header totals render in this currency
    /// (converting each tx from its own currency) instead of `historyCurrency`.
    /// Used by SubscriptionDetailView to show daily totals in the base currency
    /// while the per-row cards stay in the subscription's native currency.
    let historySummaryCurrencyOverride: String?
    let accountsById: [String: Account]
    let styleHelper: (Transaction) -> CategoryStyleData
    let viewModel: TransactionsViewModel?
    let categoriesViewModel: CategoriesViewModel?
    let accountsViewModel: AccountsViewModel?
    let balanceCoordinator: BalanceCoordinator?
    let historyRowOverlay: (Transaction) -> HistoryOverlay
    let toolbarMenu: MenuContent
    /// Title shown in the nav bar AFTER the hero scrolls out of view.
    let navigationTitle: String
    /// Optional amount shown under `navigationTitle` (formatted with `navigationCurrency`)
    /// once the hero scrolls out. Typically mirrors the hero's `primaryAmount`.
    let navigationAmount: Double?
    /// Currency for `navigationAmount`. Ignored if amount is nil.
    let navigationCurrency: String?

    /// Tracks whether the hero has scrolled past the nav bar. Drives the inline
    /// title/subtitle fade-in inside `.toolbar(.principal)`.
    @State private var isNavTitleVisible: Bool = false

    init(
        navigationTitle: String = "",
        navigationAmount: Double? = nil,
        navigationCurrency: String? = nil,
        primaryAction: ActionConfig? = nil,
        secondaryAction: ActionConfig? = nil,
        tertiaryAction: ActionConfig? = nil,
        infoRows: [InfoRowConfig] = [],
        transactions: [Transaction] = [],
        historyCurrency: String? = nil,
        historySummaryCurrencyOverride: String? = nil,
        accountsById: [String: Account] = [:],
        styleHelper: @escaping (Transaction) -> CategoryStyleData = { _ in
            CategoryStyleData.fallback
        },
        viewModel: TransactionsViewModel? = nil,
        categoriesViewModel: CategoriesViewModel? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        balanceCoordinator: BalanceCoordinator? = nil,
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder customSections: () -> CustomSections,
        @ViewBuilder historyRowOverlay: @escaping (Transaction) -> HistoryOverlay,
        @ViewBuilder toolbarMenu: () -> MenuContent
    ) {
        self.navigationTitle = navigationTitle
        self.navigationAmount = navigationAmount
        self.navigationCurrency = navigationCurrency
        self.primaryAction = primaryAction
        self.secondaryAction = secondaryAction
        self.tertiaryAction = tertiaryAction
        self.infoRows = infoRows
        self.hero = hero()
        self.customSections = customSections()
        self.transactions = transactions
        self.historyCurrency = historyCurrency
        self.historySummaryCurrencyOverride = historySummaryCurrencyOverride
        self.accountsById = accountsById
        self.styleHelper = styleHelper
        self.viewModel = viewModel
        self.categoriesViewModel = categoriesViewModel
        self.accountsViewModel = accountsViewModel
        self.balanceCoordinator = balanceCoordinator
        self.historyRowOverlay = historyRowOverlay
        self.toolbarMenu = toolbarMenu()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                hero
                    .screenPadding()
                    // DesignKit: the hero stretches when pulled down and drifts away slower,
                    // fading, as the screen scrolls.
                    .scrollHero()

                if primaryAction != nil || secondaryAction != nil || tertiaryAction != nil {
                    actionsBar.screenPadding()
                }

                if !infoRows.isEmpty {
                    infoRowsCard.screenPadding()
                }

                customSections

                if !transactions.isEmpty {
                    GroupedTransactionList(
                        transactions: transactions,
                        displayCurrency: historyCurrency,
                        accountsById: accountsById,
                        styleHelper: styleHelper,
                        viewModel: viewModel,
                        categoriesViewModel: categoriesViewModel,
                        accountsViewModel: accountsViewModel,
                        balanceCoordinator: balanceCoordinator,
                        summaryCurrencyOverride: historySummaryCurrencyOverride,
                        rowOverlay: historyRowOverlay
                    )
                    .screenPadding()
                }
            }
            .padding(.vertical, AppSpacing.md)
        }
        // The history rows render in a LazyVStack, where `.swipeActions` used to be a
        // no-op. iOS 27 honors them once the scroll container opts in; on iOS 26 the
        // `.contextMenu` mirror on TransactionCard remains the only path.
        .swipeActionsContainerIfAvailable()
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y > entityDetailNavTitleThreshold
        } action: { _, shouldShow in
            isNavTitleVisible = shouldShow
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: AppSpacing.xxs) {
                    Text(navigationTitle)
                        .font(AppTypography.bodyEmphasis)
                        .lineLimit(1)
                    if let navigationAmount, let navigationCurrency {
                        FormattedAmountText(
                            amount: navigationAmount,
                            currency: navigationCurrency,
                            fontSize: AppTypography.caption,
                            color: .secondary
                        )
                        .lineLimit(1)
                    }
                }
                .opacity(isNavTitleVisible ? 1 : 0)
                .animation(AppAnimation.smooth, value: isNavTitleVisible)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    toolbarMenu
                } label: {
                    Image(symbol: "ellipsis")
                }
            }
        }
    }


    @ViewBuilder
    private var actionsBar: some View {
        // Group the glass buttons so they share one sampling region (glass can't
        // sample other glass). Container spacing matches the HStack spacing.
        GlassEffectContainer(spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.md) {
                if let primaryAction {
                    DSButton(
                        primaryAction.title,
                        systemImage: primaryAction.systemImage,
                        iconPlacement: .top,
                        role: primaryAction.role == .destructive ? .destructive : .normal,
                        action: primaryAction.action
                    )
                }
                if let secondaryAction {
                    DSButton(
                        secondaryAction.title,
                        systemImage: secondaryAction.systemImage,
                        iconPlacement: .top,
                        role: secondaryAction.role == .destructive ? .destructive : .normal,
                        action: secondaryAction.action
                    )
                }
                if let tertiaryAction {
                    DSButton(
                        tertiaryAction.title,
                        systemImage: tertiaryAction.systemImage,
                        iconPlacement: .top,
                        role: tertiaryAction.role == .destructive ? .destructive : .normal,
                        action: tertiaryAction.action
                    )
                }
            }
        }
    }

    /// The detail rows in a `FormSection`: 12 pt above and below each row (the `.info` preset),
    /// the section's divider under each row's text (DesignKit 8.6.0, one rhythm for every card).
    @ViewBuilder
    private var infoRowsCard: some View {
        FormSection {
            ForEach(infoRows) { row in
                UniversalRow(
                    config: .info,
                    leadingIcon: row.icon.map {
                        .sfSymbol($0, color: row.iconColor, size: AppIconSize.lg)
                    }
                ) {
                    InfoRowLayout(label: row.label) {
                        if let display = row.amountDisplay {
                            FormattedAmountText(
                                amount: display.amount,
                                currency: display.currency,
                                prefix: display.prefix,
                                fontSize: AppTypography.bodyEmphasis,
                                fontWeight: .semibold,
                                color: AppColors.Text.primary
                            )
                        } else if let custom = row.valueContent {
                            custom
                        } else {
                            Text(row.value)
                                .font(AppTypography.bodyEmphasis)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } trailing: {
                    row.trailing ?? AnyView(EmptyView())
                }
            }
        }
    }
}

// MARK: - Scroll Tracking

/// When the ScrollView's vertical content offset exceeds this value, the inline nav title
/// fades in. Tuned to approximate typical hero height (icon + title + amount ≈ 160pt minus
/// the nav bar). Tune per-screen in the future if heroes diverge significantly.
private let entityDetailNavTitleThreshold: CGFloat = 120

// MARK: - Convenience overloads for optional generic slots
//
// Swift can't infer the CustomSections / HistoryOverlay generics from default
// parameters alone. These overloads let callers omit either slot cleanly by
// pinning the generic to EmptyView.

extension EntityDetailScaffold where CustomSections == EmptyView, HistoryOverlay == EmptyView {
    init(
        navigationTitle: String = "",
        navigationAmount: Double? = nil,
        navigationCurrency: String? = nil,
        primaryAction: ActionConfig? = nil,
        secondaryAction: ActionConfig? = nil,
        tertiaryAction: ActionConfig? = nil,
        infoRows: [InfoRowConfig] = [],
        transactions: [Transaction] = [],
        historyCurrency: String? = nil,
        historySummaryCurrencyOverride: String? = nil,
        accountsById: [String: Account] = [:],
        styleHelper: @escaping (Transaction) -> CategoryStyleData = { _ in
            CategoryStyleData.fallback
        },
        viewModel: TransactionsViewModel? = nil,
        categoriesViewModel: CategoriesViewModel? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        balanceCoordinator: BalanceCoordinator? = nil,
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder toolbarMenu: () -> MenuContent
    ) {
        self.init(
            navigationTitle: navigationTitle,
            navigationAmount: navigationAmount,
            navigationCurrency: navigationCurrency,
            primaryAction: primaryAction,
            secondaryAction: secondaryAction,
            tertiaryAction: tertiaryAction,
            infoRows: infoRows,
            transactions: transactions,
            historyCurrency: historyCurrency,
            historySummaryCurrencyOverride: historySummaryCurrencyOverride,
            accountsById: accountsById,
            styleHelper: styleHelper,
            viewModel: viewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            balanceCoordinator: balanceCoordinator,
            hero: hero,
            customSections: { EmptyView() },
            historyRowOverlay: { _ in EmptyView() },
            toolbarMenu: toolbarMenu
        )
    }
}

extension EntityDetailScaffold where CustomSections == EmptyView {
    init(
        navigationTitle: String = "",
        navigationAmount: Double? = nil,
        navigationCurrency: String? = nil,
        primaryAction: ActionConfig? = nil,
        secondaryAction: ActionConfig? = nil,
        tertiaryAction: ActionConfig? = nil,
        infoRows: [InfoRowConfig] = [],
        transactions: [Transaction] = [],
        historyCurrency: String? = nil,
        historySummaryCurrencyOverride: String? = nil,
        accountsById: [String: Account] = [:],
        styleHelper: @escaping (Transaction) -> CategoryStyleData = { _ in
            CategoryStyleData.fallback
        },
        viewModel: TransactionsViewModel? = nil,
        categoriesViewModel: CategoriesViewModel? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        balanceCoordinator: BalanceCoordinator? = nil,
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder historyRowOverlay: @escaping (Transaction) -> HistoryOverlay,
        @ViewBuilder toolbarMenu: () -> MenuContent
    ) {
        self.init(
            navigationTitle: navigationTitle,
            navigationAmount: navigationAmount,
            navigationCurrency: navigationCurrency,
            primaryAction: primaryAction,
            secondaryAction: secondaryAction,
            tertiaryAction: tertiaryAction,
            infoRows: infoRows,
            transactions: transactions,
            historyCurrency: historyCurrency,
            historySummaryCurrencyOverride: historySummaryCurrencyOverride,
            accountsById: accountsById,
            styleHelper: styleHelper,
            viewModel: viewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            balanceCoordinator: balanceCoordinator,
            hero: hero,
            customSections: { EmptyView() },
            historyRowOverlay: historyRowOverlay,
            toolbarMenu: toolbarMenu
        )
    }
}

extension EntityDetailScaffold where HistoryOverlay == EmptyView {
    init(
        navigationTitle: String = "",
        navigationAmount: Double? = nil,
        navigationCurrency: String? = nil,
        primaryAction: ActionConfig? = nil,
        secondaryAction: ActionConfig? = nil,
        tertiaryAction: ActionConfig? = nil,
        infoRows: [InfoRowConfig] = [],
        transactions: [Transaction] = [],
        historyCurrency: String? = nil,
        historySummaryCurrencyOverride: String? = nil,
        accountsById: [String: Account] = [:],
        styleHelper: @escaping (Transaction) -> CategoryStyleData = { _ in
            CategoryStyleData.fallback
        },
        viewModel: TransactionsViewModel? = nil,
        categoriesViewModel: CategoriesViewModel? = nil,
        accountsViewModel: AccountsViewModel? = nil,
        balanceCoordinator: BalanceCoordinator? = nil,
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder customSections: () -> CustomSections,
        @ViewBuilder toolbarMenu: () -> MenuContent
    ) {
        self.init(
            navigationTitle: navigationTitle,
            navigationAmount: navigationAmount,
            navigationCurrency: navigationCurrency,
            primaryAction: primaryAction,
            secondaryAction: secondaryAction,
            tertiaryAction: tertiaryAction,
            infoRows: infoRows,
            transactions: transactions,
            historyCurrency: historyCurrency,
            historySummaryCurrencyOverride: historySummaryCurrencyOverride,
            accountsById: accountsById,
            styleHelper: styleHelper,
            viewModel: viewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            balanceCoordinator: balanceCoordinator,
            hero: hero,
            customSections: customSections,
            historyRowOverlay: { _ in EmptyView() },
            toolbarMenu: toolbarMenu
        )
    }
}


// MARK: - Previews

#Preview("EntityDetailScaffold") {
    let coordinator = AppCoordinator()

    NavigationStack {
        EntityDetailScaffold(
            navigationTitle: "Sample Entity",
            primaryAction: ActionConfig(title: "Add", systemImage: "plus") {},
            secondaryAction: ActionConfig(title: "Edit", systemImage: "pencil") {},
            infoRows: [
                InfoRowConfig(icon: "calendar", label: "Created", value: "Jan 1, 2026"),
                InfoRowConfig(icon: "number", label: "Transactions", value: "42"),
                InfoRowConfig(icon: "arrow.up.circle", label: "Income", value: "250 000 ₸", iconColor: .green),
                InfoRowConfig(icon: "arrow.down.circle", label: "Expense", value: "80 000 ₸", iconColor: .red)
            ],
            transactions: [],
            historyCurrency: "KZT",
            viewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            balanceCoordinator: coordinator.balanceCoordinator,
            hero: {
                HeroSection(
                    icon: .sfSymbol("star.fill"),
                    title: "Sample Entity",
                    primaryAmount: 170_000,
                    primaryCurrency: "KZT"
                )
            },
            toolbarMenu: {
                Button("Delete", role: .destructive) {}
            }
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(TimeFilterManager())
    }
}
