//
//  CategoryDetailView.swift
//  Tenra
//
//  Detail screen for a single custom category.
//  Built on EntityDetailScaffold — mirrors AccountDetailView's composition.
//  Period-scoped via global TimeFilterManager; shows optional budget progress
//  in the hero when the expense category has a budget.
//

import SwiftUI
import os.log

private let categoryDetailLogger = Logger(subsystem: "Tenra", category: "CategoryDetailView")

struct CategoryDetailView: View {
    let transactionStore: TransactionStore
    let transactionsViewModel: TransactionsViewModel
    let categoriesViewModel: CategoriesViewModel
    let accountsViewModel: AccountsViewModel
    let category: CustomCategory
    @Environment(\.amountsHidden) private var amountsHidden

    @State private var showingEdit = false
    @State private var showingSubcategoryManager = false
    @State private var showingDeleteConfirm = false
    @State private var showingAddTransaction = false
    @State private var cachedTransactions: [Transaction] = []
    @State private var aggregates = CategoryAggregates(
        amountInPeriod: 0,
        amountAllTime: 0,
        avgMonthlyLast6: 0,
        totalTransactions: 0
    )

    /// Pre-built account lookup. Refreshed only when accounts mutate
    /// (via `accountsMutationVersion`), not on every body re-eval.
    @State private var accountsById: [String: Account] = [:]
    /// The last 24 months for the chart (CategoryMonthHistory), computed off the main actor.
    @State private var months: [CategoryMonthHistory.Month] = []
    /// How the current budget period goes; nil without a budget.
    @State private var budgetPace: BudgetPace?

    @Environment(\.dismiss) private var dismiss
    @Environment(TimeFilterManager.self) private var timeFilterManager

    /// Live category lookup — reflects edits (e.g. budget changes) without re-navigation.
    /// O(1) via `categoryById`; falls back to the navigation-time snapshot if the
    /// category was deleted while detail is on screen.
    private var liveCategory: CustomCategory {
        transactionStore.categoryById[category.id] ?? category
    }

    /// Combined equatable trigger — changes when transactions mutate, when the
    /// global period filter changes, when the budget amount changes, or when the
    /// FX-rate cache is updated.
    ///
    /// `mutationVersion` is `@ObservationIgnored`, so reading it alone never re-evaluates the
    /// body: an edited transaction left the screen stale until it was reopened. Reading the
    /// observable `transactions` (its count, nothing is copied) registers the subscription,
    /// as in `SubscriptionDetailView`; the key itself stays the cheap scalar counters.
    private var refreshTrigger: RefreshKey {
        _ = transactionStore.transactions.count
        return RefreshKey(
            mutationVersion: transactionStore.mutationVersion,
            categoriesVersion: transactionStore.categoriesMutationVersion,
            ratesVersion: transactionStore.currencyRatesVersion,
            filterHash: timeFilterManager.currentFilter.hashValue,
            categoryId: category.id,
            budgetAmount: liveCategory.budgetAmount ?? -1,
            day: Calendar.current.startOfDay(for: Date())
        )
    }

    private struct RefreshKey: Equatable {
        let mutationVersion: Int
        let categoriesVersion: Int
        let ratesVersion: Int
        let filterHash: Int
        let categoryId: String
        let budgetAmount: Double
        /// The budget's pace runs through today.
        let day: Date
    }

    private func refreshData() async {
        let name = liveCategory.name
        budgetPace = CategoryBudgetService(store: transactionStore).budgetPace(for: liveCategory)

        // O(1) lookup via maintained index — no full-array scan.
        let bucket = transactionStore.transactionsByCategoryName[name] ?? []
        cachedTransactions = bucket.sorted { $0.date > $1.date }

        // The chart's months leave out the accounts outside the total balance, as the totals do;
        // the history below keeps every row.
        let mine = CountedMoney(accounts: transactionStore.accounts).transactions(cachedTransactions)
        let isIncome = liveCategory.type == .income
        let baseCurrency = transactionsViewModel.appSettings.baseCurrency
        months = await Task.detached(priority: .userInitiated) {
            CategoryMonthHistory.months(of: mine, income: isIncome, baseCurrency: baseCurrency)
        }.value

        let range = timeFilterManager.currentFilter.dateRange()
        aggregates = CategoryAggregatesCalculator.compute(
            categoryName: name,
            periodStart: range.start,
            periodEnd: range.end,
            baseCurrency: transactionsViewModel.appSettings.baseCurrency,
            store: transactionStore
        )
    }

    var body: some View {
        let baseCurrency = transactionsViewModel.appSettings.baseCurrency

        EntityDetailScaffold(
            navigationTitle: liveCategory.name,
            navigationAmount: aggregates.amountInPeriod,
            navigationCurrency: baseCurrency,
            primaryAction: ActionConfig(
                title: String(localized: "category.detail.actions.addTransaction", defaultValue: "Add transaction"),
                systemImage: "plus",
                action: { showingAddTransaction = true }
            ),
            secondaryAction: ActionConfig(
                title: String(localized: "subcategory.reorder", defaultValue: "Subcategories"),
                systemImage: "list.bullet",
                action: { showingSubcategoryManager = true }
            ),
            infoRows: infoRowConfigs(),
            transactions: cachedTransactions,
            historyCurrency: baseCurrency,
            accountsById: accountsById,
            styleHelper: { tx in
                CategoryStyleHelper.cached(
                    category: tx.category,
                    type: tx.type,
                    customCategories: categoriesViewModel.customCategories
                )
            },
            viewModel: transactionsViewModel,
            categoriesViewModel: categoriesViewModel,
            accountsViewModel: accountsViewModel,
            balanceCoordinator: accountsViewModel.balanceCoordinator,
            hero: {
                HeroSection(
                    icon: liveCategory.iconSource,
                    title: liveCategory.name,
                    iconTint: .monochrome(liveCategory.color),
                    primaryAmount: aggregates.amountInPeriod,
                    primaryCurrency: baseCurrency,
                    subtitle: timeFilterManager.currentFilter.displayName,
                    progress: budgetProgress()
                )
            },
            customSections: {
                budgetPaceCard(baseCurrency: baseCurrency)
                monthlyChart(baseCurrency: baseCurrency)
            },
            toolbarMenu: { toolbarMenu }
        )
        .heroAccentGlow(icon: liveCategory.iconSource, tint: .monochrome(liveCategory.color))
        // The chart is dragged sideways: a miss beside it does not close the screen.
        .backSwipeFromEdge()
        .sheet(isPresented: $showingEdit) {
            CategoryEditView(
                categoriesViewModel: categoriesViewModel,
                transactionsViewModel: transactionsViewModel,
                category: liveCategory,
                type: liveCategory.type,
                onSave: { updatedCategory in
                    HapticManager.success()
                    categoriesViewModel.updateCategory(updatedCategory)
                    transactionsViewModel.invalidateCaches()
                    showingEdit = false
                },
                onCancel: { showingEdit = false }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .navigationDestination(isPresented: $showingAddTransaction) {
            // Category is already known — push the add-transaction form directly
            // with the category preselected, skipping the picker grid.
            TransactionAddModal(
                category: liveCategory.name,
                type: liveCategory.type,
                currency: transactionsViewModel.appSettings.baseCurrency,
                accounts: accountsViewModel.accounts,
                transactionsViewModel: transactionsViewModel,
                categoriesViewModel: categoriesViewModel,
                accountsViewModel: accountsViewModel,
                transactionStore: transactionStore,
                usageSource: .category,
                onDismiss: { showingAddTransaction = false }
            )
            .environment(timeFilterManager)
        }
        .sheet(isPresented: $showingSubcategoryManager) {
            SubcategoryReorderView(
                categoriesViewModel: categoriesViewModel,
                categoryId: liveCategory.id
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        // The same alert as the categories list (CategoriesManagementView).
        .alert(String(localized: "category.deleteTitle"), isPresented: $showingDeleteConfirm) {
            Button(String(localized: "button.cancel"), role: .cancel) {}
            Button(String(localized: "category.deleteOnlyCategory"), role: .destructive) {
                performDelete(deleteTransactions: false)
            }
            Button(String(localized: "category.deleteCategoryAndTransactions"), role: .destructive) {
                performDelete(deleteTransactions: true)
            }
        } message: {
            Text(String(format: String(localized: "category.deleteMessage"), liveCategory.name))
        }
        .task(id: refreshTrigger) {
            await refreshData()
        }
        .task(id: transactionStore.accountsMutationVersion) {
            accountsById = Dictionary(uniqueKeysWithValues: transactionStore.accounts.map { ($0.id, $0) })
        }
    }

    // MARK: - Budget pace

    /// The budget's current period (its own, whatever period the screen shows): what is left,
    /// the line of it against the even pace, how much a day remains (DesignKit's
    /// `SpendPaceChart`, 9.17.0). Hidden without a budget.
    @ViewBuilder
    private func budgetPaceCard(baseCurrency: String) -> some View {
        if let budgetPace {
            SpendPaceChart(
                spent: budgetPace.spentByDay,
                limit: budgetPace.limit,
                days: budgetPace.days,
                currency: baseCurrency,
                title: paceTitle(budgetPace)
            )
            .screenPadding()
        }
    }

    /// "Budget, 1 Dec – 31 Dec": the period in the person's date format.
    private func paceTitle(_ pace: BudgetPace) -> String {
        let budget = String(localized: "category.detail.budget", defaultValue: "Budget")
        guard let last = Calendar.current.date(byAdding: .day, value: pace.days - 1, to: pace.start) else { return budget }
        let from = DateFormatters.day(pace.start, includeYear: false, abbreviated: true)
        let to = DateFormatters.day(last, includeYear: false, abbreviated: true)
        return "\(budget), \(from) – \(to)"
    }

    // MARK: - Monthly chart

    private enum ChartKey {
        static let total = "total"
        static let yearAgo = "yearAgo"
        static let forecast = "forecast"
    }

    /// The last 24 months as bars (DesignKit 8.3.0), so the chart opens with this month in the
    /// middle of its 12-month window: this month fading towards its forecast,
    /// the same month a year ago behind each bar, a monthly budget as a line that turns the
    /// bars past it orange. The person's chart options (`ChartOptionsHost`) add the average and
    /// the highs and lows, or hide the forecast and the year ago. None until a month has money.
    @ViewBuilder
    private func monthlyChart(baseCurrency: String) -> some View {
        if months.contains(where: { $0.total > 0 }) {
            let category = liveCategory
            let title = String(localized: "merchant.detail.byMonth")
            let series: ChartSeries<ChartValuePoint> = .keyed(
                ChartKey.total, name: title, coloring: .solid(category.color), baseline: .zero,
                better: category.type == .income ? .higher : .lower,
                projectedKey: ChartKey.forecast, comparisonKey: ChartKey.yearAgo
            )
            let points: [ChartValuePoint] = months.map { month in
                var values = [ChartKey.total: month.total]
                if let yearAgo = month.yearAgo { values[ChartKey.yearAgo] = yearAgo }
                if let forecast = month.forecast { values[ChartKey.forecast] = forecast }
                return ChartValuePoint(
                    label: month.key,
                    axisLabel: PeriodAxisLabel.month(month.start),
                    title: month.start.formatted(.dateTime.month(.wide).year()),
                    isPartial: month.isCurrent,
                    values: values
                )
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                SectionHeader(title)
                    .screenPadding()
                // Charts bleed to the screen edges (docs/domains/charts.md).
                BarChart(
                    dataPoints: points,
                    series: series,
                    valueFormat: .currency(baseCurrency),
                    referenceLines: monthlyBudgetLine
                )
            }
        }
    }

    /// A monthly budget across the chart: the bars past it turn orange.
    private var monthlyBudgetLine: [ChartReferenceLine] {
        guard liveCategory.type != .income, liveCategory.budgetPeriod == .monthly,
              let budget = liveCategory.budgetAmount, budget > 0 else { return [] }
        return [.value(budget, label: String(localized: "category.detail.budget", defaultValue: "Budget"),
                       color: AppColors.Status.warning, aboveColor: AppColors.Status.warning)]
    }

    // MARK: - Delete

    private func performDelete(deleteTransactions: Bool) {
        HapticManager.warning()
        let target = liveCategory

        if deleteTransactions {
            let categoryName = target.name
            let categoryType = target.type
            guard let store = transactionsViewModel.transactionStore else {
                categoryDetailLogger.error("transactionStore nil — cannot delete transactions for category")
                categoriesViewModel.deleteCategory(target, deleteTransactions: true)
                dismiss()
                return
            }
            Task {
                await store.deleteTransactions(forCategoryName: categoryName, type: categoryType)
                categoriesViewModel.deleteCategory(target, deleteTransactions: true)
                transactionsViewModel.recalculateAccountBalances()
                transactionsViewModel.clearAndRebuildAggregateCache()
            }
        } else {
            categoriesViewModel.deleteCategory(target, deleteTransactions: false)
            transactionsViewModel.clearAndRebuildAggregateCache()
        }

        dismiss()
    }

    // MARK: - Budget progress

    private func budgetProgress() -> ProgressConfig? {
        guard let total = scaledBudgetTotal() else { return nil }
        let utilization = total > 0 ? aggregates.amountInPeriod / total : 0
        // label intentionally nil — the budget % is already shown in the info rows,
        // so rendering it under the hero would duplicate it. The ring still shows.
        return ProgressConfig(
            current: aggregates.amountInPeriod,
            total: total,
            label: nil,
            color: budgetColor(for: utilization)
        )
    }

    private func budgetColor(for utilization: Double) -> Color {
        if utilization <= 0.75 { return .green }
        if utilization <= 1.0 { return .orange }
        return .red
    }

    /// The budget limit scaled to the currently selected time-filter period.
    ///
    /// A budget is defined per `budgetPeriod` (weekly / monthly / yearly). When the user
    /// scopes the detail screen to a different period (e.g. "This year"), the limit is
    /// scaled to match so the "spent / limit" comparison stays meaningful. Returns nil
    /// when there's no budget, or for the unbounded "All time" filter where a scaled
    /// limit is meaningless.
    private func scaledBudgetTotal() -> Double? {
        guard liveCategory.type == .expense,
              let budget = liveCategory.budgetAmount, budget > 0 else { return nil }
        let preset = timeFilterManager.currentFilter.preset
        guard preset != .allTime else { return nil }
        return budget * budgetPeriodMultiplier(preset: preset, budgetPeriod: liveCategory.budgetPeriod)
    }

    private func budgetPeriodMultiplier(
        preset: TimeFilterPreset,
        budgetPeriod: CustomCategory.BudgetPeriod
    ) -> Double {
        // Exact multipliers when the selected range aligns with the budget unit —
        // avoids the day-count drift that would make "This month" read e.g. 101.8%.
        switch (budgetPeriod, preset) {
        case (.monthly, .thisMonth), (.monthly, .lastMonth): return 1
        case (.monthly, .thisYear), (.monthly, .lastYear): return 12
        case (.weekly, .thisWeek): return 1
        case (.yearly, .thisYear), (.yearly, .lastYear): return 1
        default: break
        }
        // Otherwise scale by the ratio of days in the selected range to days in the
        // budget unit (e.g. weekly budget viewed over "This year").
        let range = timeFilterManager.currentFilter.dateRange()
        let periodDays = max(range.end.timeIntervalSince(range.start) / 86_400, 1)
        let budgetPeriodDays: Double
        switch budgetPeriod {
        case .weekly: budgetPeriodDays = 7
        case .monthly: budgetPeriodDays = 30.4375
        case .yearly: budgetPeriodDays = 365.25
        }
        return periodDays / budgetPeriodDays
    }

    // MARK: - Info rows

    private func infoRowConfigs() -> [InfoRowConfig] {
        let baseCurrency = transactionsViewModel.appSettings.baseCurrency
        var rows: [InfoRowConfig] = []

        // Type
        let typeLabel = liveCategory.type == .expense
            ? String(localized: "category.detail.type.expense", defaultValue: "Expense")
            : String(localized: "category.detail.type.income", defaultValue: "Income")
        rows.append(InfoRowConfig(
            icon: liveCategory.type == .expense ? "arrow.up.circle" : "arrow.down.circle",
            label: String(localized: "accounts.type", defaultValue: "Type"),
            value: typeLabel
        ))

        // Budget (expense only, when set) — scaled to the selected period.
        if let budgetTotal = scaledBudgetTotal() {
            let spent = amountsHidden
                ? Formatting.hiddenAmount(currency: baseCurrency)
                : Formatting.formatCurrencySmart(aggregates.amountInPeriod, currency: baseCurrency)
            let total = amountsHidden
                ? Formatting.hiddenAmount(currency: baseCurrency)
                : Formatting.formatCurrencySmart(budgetTotal, currency: baseCurrency)
            let pct = Int((min(max(aggregates.amountInPeriod / budgetTotal, 0), 1) * 100).rounded())
            let spentAmount = aggregates.amountInPeriod
            rows.append(InfoRowConfig(
                icon: "chart.pie",
                label: String(localized: "category.detail.budget", defaultValue: "Budget"),
                value: "\(spent) / \(total) (\(pct)%)",
                valueContent: AnyView(
                    HStack(spacing: AppSpacing.xxs) {
                        // Spent against the budget (DesignKit's SpentBudgetText).
                        SpentBudgetText(
                            spent: spentAmount,
                            budget: budgetTotal,
                            currency: baseCurrency,
                            font: AppTypography.bodyEmphasis,
                            fontWeight: .semibold,
                            amountColor: AppColors.Text.primary,
                            separatorColor: AppColors.Text.tertiary
                        )
                        Text("(\(pct)%)")
                            .font(AppTypography.bodyEmphasis)
                            .foregroundStyle(AppColors.Text.secondary)
                    }
                )
            ))
        }

        // Avg monthly (last 6 months)
        rows.append(InfoRowConfig(
            icon: "calendar",
            label: String(localized: "category.detail.avgMonthly", defaultValue: "Avg. per month"),
            amount: aggregates.avgMonthlyLast6,
            currency: baseCurrency
        ))

        // Total amount, all time
        let totalLabel = liveCategory.type == .expense
            ? String(localized: "category.detail.totalSpent", defaultValue: "Total spent")
            : String(localized: "category.detail.totalEarned", defaultValue: "Total earned")
        rows.append(InfoRowConfig(
            icon: "sum",
            label: totalLabel,
            amount: aggregates.amountAllTime,
            currency: baseCurrency
        ))

        return rows
    }

    // MARK: - Toolbar menu

    @ViewBuilder
    private var toolbarMenu: some View {
        AskAssistantMenuItem(topic: .category(name: liveCategory.name, isIncome: liveCategory.type == .income))

        Button {
            showingEdit = true
        } label: {
            Label(String(localized: "button.edit"), symbol: "pencil")
        }

        Divider()

        Button(role: .destructive) {
            showingDeleteConfirm = true
        } label: {
            Label(String(localized: "button.delete"), symbol: "trash")
        }
    }
}


// MARK: - Previews

#Preview("Category Detail View") {
    let coordinator = AppCoordinator()
    let timeFilterManager = TimeFilterManager()
    let sampleCategory = coordinator.categoriesViewModel.customCategories.first(where: { $0.type == .expense })
        ?? CustomCategory(
            name: "Groceries",
            iconSource: .sfSymbol("cart.fill"),
            colorHex: "#34C759",
            type: .expense,
            budgetAmount: 120_000
        )

    NavigationStack {
        CategoryDetailView(
            transactionStore: coordinator.transactionStore,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            category: sampleCategory
        )
        .environment(coordinator)
        .environment(coordinator.transactionStore)
        .environment(timeFilterManager)
    }
}
