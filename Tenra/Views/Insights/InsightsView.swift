//
//  InsightsView.swift
//  Tenra
//
//  Analytics, around three questions (docs/domains/insights.md §The screen): how the period goes
//  (PeriodOverviewSection), whether the money lasts until payday (UntilPaydayCard) and what is worth
//  a look (AttentionSection); then where the money went, the reserve and the rest of the figures.
//  The first week of recording has a page of its own (FirstDaysSection).
//
//  The period menu is in the toolbar. Every card opens its page by value (InsightsPage, Insight):
//  the stack's destinations are registered outside the part a format change rebuilds.
//

import SwiftUI

struct InsightsView: View {
    // MARK: - Dependencies

    @Bindable var insightsViewModel: InsightsViewModel
    /// `FormatSettings.version` on the Analytics tab: the feed (not the stack's destinations,
    /// registered after it) rebuilds when the date or amount format changes, so a page opened
    /// from it stays open (TabViews).
    var formatsVersion = 0

    @Environment(AppCoordinator.self) private var coordinator

    private var isFirstWeek: Bool {
        insightsViewModel.recordedDays < FirstDaysSection.weekDays
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                if !insightsViewModel.isLoading && !insightsViewModel.hasData {
                    emptyState
                        .transition(.skeletonReveal)
                } else if !insightsViewModel.hasComputed {
                    // Until the screen is computed once: its own shapes.
                    skeleton
                        .transition(.opacity)
                } else {
                    // The first computed screen comes into focus where its skeleton was; later
                    // recomputes keep it, the parts that follow the period fading.
                    VStack(spacing: AppSpacing.xxl) {
                        if isFirstWeek { firstWeek } else { sections }
                    }
                    .transition(.skeletonReveal)
                }
            }
            .padding(.vertical, AppSpacing.md)
            .readableWidth()
            // Only the first load's switch from the skeleton animates here; each section's
            // ContentRevealModifier owns its own opacity on later loads.
            .animation(AppAnimation.smooth, value: insightsViewModel.hasComputed)
        }
        // A new format rebuilds the feed only: the destinations below and the pages they
        // opened stay. Every card opens its page by value for that (InsightsPage).
        .id(formatsVersion)
        // The chart is dragged sideways and nothing is pushed under it: the tab's root.
        .navigationTitle(String(localized: "insights.title"))
        .navigationBarTitleDisplayMode(.large)
        // A plain push, no zoom out of the card: a zoom closes by a swipe from anywhere, and a
        // miss beside the chart closed the screen.
        .navigationDestination(for: Insight.self) { insight in
            insightDetailView(for: insight)
                .usageOnce(.insightCard(insight.type))
        }
        .navigationDestination(for: InsightsPage.self) { page in
            insightsPage(page)
                .usageOnce(.insightPage(page))
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                // In the first week there is nothing to compare: no periods to choose.
                if !isFirstWeek || !insightsViewModel.hasComputed { periodMenu }
            }
        }
        .onChange(of: insightsViewModel.currentGranularity) { _, granularity in
            HapticManager.light()
            UsageEvents.shared.count(.insightPeriod(granularity))
        }
        .usageFeature(.analytics)
        // Lazy compute — onAppear triggers computation only if stale;
        // onDisappear stops background recomputes on transaction changes.
        .task {
            insightsViewModel.onAppear()
        }
        .onDisappear {
            insightsViewModel.onDisappear()
        }
    }

    private var periodMenu: some View {
        Menu {
            Picker("", selection: $insightsViewModel.currentGranularity) {
                ForEach(InsightGranularity.allCases) { g in
                    Label(g.displayName, symbol: g.icon)
                        .tag(g)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(symbol: insightsViewModel.currentGranularity.icon)
                Text(insightsViewModel.currentGranularity.displayName)
                Image(symbol: "chevron.down")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
        .accessibilityLabel(String(localized: "accessibility.insights.granularityPicker"))
        .accessibilityValue(insightsViewModel.currentGranularity.displayName)
    }

    /// Not on the store's pictures, which stay long after the window closes.
    private var showsYearReview: Bool {
        #if DEBUG
        if ScreenshotDemoMode.isActive { return false }
        #endif
        return YearReviewWindow.year(on: Date()) != nil
    }

    // MARK: - Sections

    @ViewBuilder
    private var sections: some View {
        let store = coordinator.transactionStore
        let steady = insightsViewModel.steadyInsights
        let found = AttentionItem.items(
            from: steady, categories: store.categories, series: store.recurringSeries,
            baseCurrency: insightsViewModel.baseCurrency, isHidden: AttentionDismissals.shared.hides
        )
        // The week's review takes the last of the three places, about what the others do not name.
        let review = WeekReviewAnswers.shared.remaining(
            of: insightsViewModel.weekReview, besides: Set(found.prefix(AttentionItem.limit - 1).map(\.subject))
        )
        let attention = review.isEmpty ? found : Array(found.prefix(AttentionItem.limit - 1))
        VStack(spacing: AppSpacing.lg) {
            PeriodOverviewSection(
                overview: insightsViewModel.overview,
                totals: PeriodOverview.Totals(
                    income: insightsViewModel.currentBucketIncome, expenses: insightsViewModel.currentBucketExpenses
                ),
                months: insightsViewModel.currentGranularity == .allTime ? insightsViewModel.monthPoints : [],
                currency: insightsViewModel.baseCurrency,
                onAsk: AssistantAvailability.isAvailable ? { coordinator.ask(about: .question($0)) } : nil
            )
            .contentReveal(isReady: !insightsViewModel.isLoading)
            UntilPaydayCard()
                .screenPadding()
            // The year in review, from 15 December to 31 January (YearReviewLink). Outside the
            // window not even its empty frame, which would take the stack's spacing.
            if showsYearReview {
                YearReviewLink()
                    .screenPadding()
            }
        }
        AttentionSection(items: attention, reviewQuestions: review.count)
        WhereMoneyWentSection(
            insights: insightsViewModel.insights,
            overview: insightsViewModel.overview,
            currency: insightsViewModel.baseCurrency
        )
        .contentReveal(isReady: !insightsViewModel.isLoading)
        ReserveSection(
            score: insightsViewModel.healthScore, insights: steady, currency: insightsViewModel.baseCurrency
        )
        AllFiguresSection(
            insights: steady,
            shown: Set(attention.map(\.insight.id)),
            balance: insightsViewModel.availableBalance,
            currency: insightsViewModel.baseCurrency
        )
    }

    @ViewBuilder
    private var firstWeek: some View {
        let store = coordinator.transactionStore
        FirstDaysSection(
            summary: .make(
                transactions: CountedMoney(accounts: store.accounts).transactions(store.transactions),
                categories: store.categories, baseCurrency: insightsViewModel.baseCurrency
            ),
            days: max(1, insightsViewModel.recordedDays),
            currency: insightsViewModel.baseCurrency
        )
        UntilPaydayCard(isFirstWeek: true)
            .screenPadding()
    }

    // MARK: - Skeleton

    /// First load: the screen's own shapes instead of a blank page. Later reloads keep the shown
    /// content.
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxl) {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Skeleton(height: 32, cornerRadius: AppRadius.lg)
                SkeletonText(AppTypography.h1, width: 200)
                OverlayLineChartSkeleton()
                MetricCardSkeleton()
            }
            .screenPadding()
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeaderSkeleton(style: .large)
                VStack(spacing: AppSpacing.md) {
                    ForEach(0..<2, id: \.self) { _ in MetricCardSkeleton() }
                }
                .screenPadding()
            }
        }
        .skeletonLoadingLabel()
    }

    // MARK: - Pages

    /// Summary detail scoped to one metric: the amount over the chart opens its periods.
    private func summaryDetail(focus: SummaryDetailFocus) -> InsightsSummaryDetailView {
        InsightsSummaryDetailView(
            totalIncome: insightsViewModel.totalIncome,
            totalExpenses: insightsViewModel.totalExpenses,
            netFlow: insightsViewModel.netFlow,
            currentBucketIncome: insightsViewModel.currentBucketIncome,
            currentBucketExpenses: insightsViewModel.currentBucketExpenses,
            currentBucketNetFlow: insightsViewModel.currentBucketNetFlow,
            previousBucketIncome: insightsViewModel.previousBucketIncome,
            previousBucketExpenses: insightsViewModel.previousBucketExpenses,
            previousBucketNetFlow: insightsViewModel.previousBucketNetFlow,
            bucketLabel: insightsViewModel.currentBucketLabel,
            currency: insightsViewModel.baseCurrency,
            periodDataPoints: insightsViewModel.periodDataPoints,
            granularity: insightsViewModel.currentGranularity,
            focus: focus
        )
    }

    /// A page a card opens, read from the view model when it shows (live, as the feed).
    @ViewBuilder
    private func insightsPage(_ page: InsightsPage) -> some View {
        switch page {
        case .healthScore:
            if let score = insightsViewModel.healthScore {
                FinancialHealthDetailView(score: score)
            }
        case .summary(let focus):
            summaryDetail(focus: focus)
        case .balance:
            balanceDestination
        case .category(let key):
            categoryPage(key)
        case .merchant(let name):
            MerchantDetailView(
                merchant: name,
                transactionsViewModel: coordinator.transactionsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                accountsViewModel: coordinator.accountsViewModel
            )
        case .whatIf:
            WhatIfView()
        case .subscription(let seriesId):
            subscriptionPage(seriesId)
        case .weekReview:
            weekReviewPage
        }
    }

    /// Its questions are taken once, when it opens: an answer changes what the next pass would ask.
    @ViewBuilder
    private var weekReviewPage: some View {
        let shown = AttentionItem.items(
            from: insightsViewModel.steadyInsights, categories: coordinator.transactionStore.categories,
            series: coordinator.transactionStore.recurringSeries, baseCurrency: insightsViewModel.baseCurrency,
            limit: AttentionItem.limit - 1, isHidden: AttentionDismissals.shared.hides
        )
        WeekReviewView(
            questions: WeekReviewAnswers.shared.remaining(of: insightsViewModel.weekReview, besides: Set(shown.map(\.subject))),
            week: insightsViewModel.weekReview?.week ?? "",
            currency: insightsViewModel.baseCurrency
        )
    }

    @ViewBuilder
    private func subscriptionPage(_ seriesId: String) -> some View {
        if let subscription = coordinator.transactionStore.seriesById[seriesId] {
            SubscriptionDetailView(
                transactionStore: coordinator.transactionStore,
                transactionsViewModel: coordinator.transactionsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                accountsViewModel: coordinator.accountsViewModel,
                subscription: subscription
            )
        }
    }

    /// A category's own page, on the shown period.
    private func categoryPage(_ key: String) -> some View {
        let style = AttentionItem.style(ofCategory: key, in: coordinator.transactionStore.categories)
        return InsightDeepDiveView(
            categoryName: key,
            color: style.tint,
            iconSource: style.icon,
            currency: insightsViewModel.baseCurrency,
            viewModel: insightsViewModel
        )
    }

    /// Wealth insight (per-account composition) when it exists — it is computed from the
    /// SAME account filter as `availableBalance`, so the totals agree — under the card's own
    /// name, "Available balance" (the feed keeps the insight's "Accumulated capital"). Falls
    /// back to the overview summary before the first insights pass completes.
    @ViewBuilder
    private var balanceDestination: some View {
        if let wealth = insightsViewModel.insights.first(where: { $0.type == .totalWealth }) {
            InsightDetailView(
                insight: wealth,
                currency: insightsViewModel.baseCurrency,
                title: String(localized: "insights.availableBalance")
            )
        } else {
            summaryDetail(focus: .overview)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        EmptyState(
            icon: "chart.line.uptrend.xyaxis",
            title: String(localized: "insights.emptyState.title"),
            description: String(localized: "insights.emptyState.description")
        )
    }

    // MARK: - Navigation Detail Builder

    /// Builds the correct InsightDetailView variant depending on category.
    /// Spending and income insights get category drill-down (income so the deposit-interest
    /// source opens the deposits behind it); all others are read-only, the top merchant too:
    /// its rows are merchants, not categories.
    /// @ViewBuilder enables conditional branches with different generic specialisations
    /// (InsightDetailView<InsightDeepDiveView> vs InsightDetailView<Never>) without AnyView.
    @ViewBuilder
    private func insightDetailView(for insight: Insight) -> some View {
        if (insight.category == .spending || insight.category == .income) && insight.type != .topMerchant {
            InsightDetailView(insight: insight, currency: insightsViewModel.baseCurrency) { item, periodKey in
                InsightDeepDiveView(
                    categoryName: item.categoryName,
                    color: item.color,
                    iconSource: item.iconSource,
                    currency: insightsViewModel.baseCurrency,
                    viewModel: insightsViewModel,
                    periodKey: periodKey,
                    isExpenseContext: insight.category == .spending
                )
            }
        } else {
            InsightDetailView(insight: insight, currency: insightsViewModel.baseCurrency)
        }
    }
}

// MARK: - Pages

/// The pages the feed's own cards open (the health score, the figure over the chart, a category), as values: their
/// destination is registered on the stack outside the feed a format change rebuilds, so an
/// open one stays. A view link inside the feed closed with it.
enum InsightsPage: Hashable {
    case healthScore
    case summary(SummaryDetailFocus)
    case balance
    /// A category, by its key.
    case category(String)
    /// A merchant, as an operation names it (a brand by one of its points).
    case merchant(String)
    /// A subscription, by its series' id.
    case subscription(String)
    /// "What if…": the money until payday with another pace.
    case whatIf
    /// "The week in review": last week's purchases above the usual.
    case weekReview
}

// MARK: - Previews

#Preview("Insights — Loading") {
    let coordinator = AppCoordinator()
    return NavigationStack {
        InsightsView(insightsViewModel: coordinator.insightsViewModel)
            .navigationTitle(String(localized: "insights.title"))
            .navigationBarTitleDisplayMode(.large)
    }
    .environment(coordinator)
}

#Preview("Insights — Empty State") {
    // Empty InsightsViewModel with no data — shows empty state illustration
    let coordinator = AppCoordinator()
    let vm = coordinator.insightsViewModel
    return NavigationStack {
        InsightsView(insightsViewModel: vm)
            .navigationTitle(String(localized: "insights.title"))
            .navigationBarTitleDisplayMode(.large)
    }
    .environment(coordinator)
}
