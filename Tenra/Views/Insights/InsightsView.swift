//
//  InsightsView.swift
//  Tenra
//
//  Phase 23: Insights Performance & UI fixes
//  - P7: InsightsSummaryHeader now receives PeriodDataPoint directly (no per-render conversion)
//  - Loading / empty state kept; sections unchanged
//  Phase 27: Granularity picker moved to toolbar (top-left Menu)
//  Task 2: value-based NavigationLink(value:) + zoom transition via navigationDestination(for: Insight.self)
//

import SwiftUI

struct InsightsView: View {
    // MARK: - Dependencies

    @Bindable var insightsViewModel: InsightsViewModel
    /// `FormatSettings.version` on the Analytics tab: the feed (not the stack's destinations,
    /// registered after it) rebuilds when the date or amount format changes, so a page opened
    /// from it stays open (TabViews).
    var formatsVersion = 0

    // MARK: - State

    @Namespace private var insightNamespace

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                if !insightsViewModel.isLoading && !insightsViewModel.hasData {
                    emptyState
                        .transition(.skeletonReveal)
                } else if !insightsViewModel.hasComputed {
                    // Until the feed is computed once: its own shapes.
                    insightsSkeleton
                        .transition(.opacity)
                } else {
                    // The first computed feed comes into focus where its skeleton was; later
                    // recomputes keep it, each section fading with ContentRevealModifier.
                    VStack(spacing: AppSpacing.xl) {
                        insightsSummaryHeaderSection
                        insightsFilterSection
                        insightsSectionsSection
                    }
                    .transition(.skeletonReveal)
                }
            }
            .padding(.vertical, AppSpacing.md)
            // Only the first load's switch from the skeleton animates here; each section's
            // ContentRevealModifier owns its own opacity on later loads.
            .animation(AppAnimation.smooth, value: insightsViewModel.hasComputed)
        }
        // A new format rebuilds the feed only: the destinations below and the pages they
        // opened stay. Every card opens its page by value for that (InsightsPage).
        .id(formatsVersion)
        .navigationTitle(String(localized: "insights.title"))
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: Insight.self) { insight in
            insightDetailView(for: insight)
                .navigationTransition(.zoom(sourceID: insight.id, in: insightNamespace))
        }
        .navigationDestination(for: InsightsPage.self) { page in
            insightsPage(page)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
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
                    }
                }
                .accessibilityLabel(String(localized: "accessibility.insights.granularityPicker"))
                .accessibilityHint(String(localized: "accessibility.insights.granularityPickerHint"))
            }
        }
        .onChange(of: insightsViewModel.currentGranularity) { _, _ in
            HapticManager.light()
        }
        // Lazy compute — onAppear triggers computation only if stale;
        // onDisappear stops background recomputes on transaction changes.
        .task {
            insightsViewModel.onAppear()
        }
        .onDisappear {
            insightsViewModel.onDisappear()
        }
    }

    // MARK: - Category Filter Carousel

    private var categoryFilterCarousel: some View {
        UniversalCarousel(config: .filter) {
            // "All" filter
            UniversalFilterButton(
                title: String(localized: "insights.all"),
                isSelected: insightsViewModel.selectedFilter == .all,
                showChevron: false,
                onTap: {
                    HapticManager.light()
                    insightsViewModel.selectFilter(.all)
                }
            ) {
                Image(symbol: "square.grid.2x2")
            }

            // «Важное» — the cross-section critical/warning slice + health score.
            UniversalFilterButton(
                title: String(localized: "insights.filter.urgent"),
                isSelected: insightsViewModel.selectedFilter == .urgent,
                showChevron: false,
                onTap: {
                    HapticManager.light()
                    insightsViewModel.selectFilter(
                        insightsViewModel.selectedFilter == .urgent ? .all : .urgent
                    )
                }
            ) {
                Image(symbol: "exclamationmark.circle")
            }

            // Category filters
            ForEach(InsightCategory.allCases, id: \.self) { category in
                UniversalFilterButton(
                    title: category.displayName,
                    isSelected: insightsViewModel.selectedFilter == .category(category),
                    showChevron: false,
                    onTap: {
                        HapticManager.light()
                        insightsViewModel.selectFilter(
                            insightsViewModel.selectedFilter == .category(category) ? .all : .category(category)
                        )
                    }
                ) {
                    Image(symbol: category.icon)
                }
            }
        }
    }

    // MARK: - Loading Skeleton

    /// First load: the screen's own shapes (stat cards, filter chips, a section of insight
    /// cards) instead of a blank page. Later reloads keep the shown content.
    private var insightsSkeleton: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SkeletonText(AppTypography.bodyEmphasis, width: 120)
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: AppSpacing.md),
                        GridItem(.flexible(), spacing: AppSpacing.md)
                    ],
                    spacing: AppSpacing.md
                ) {
                    ForEach(0..<4, id: \.self) { _ in InsightsStatCardSkeleton() }
                }
            }
            .screenPadding()

            HStack(spacing: AppSpacing.sm) {
                ForEach(0..<4, id: \.self) { _ in
                    Skeleton(height: 36, width: 88, cornerRadius: AppRadius.xl)
                }
            }
            .shimmer()
            .screenPadding()

            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeaderSkeleton(style: .large)
                ForEach(0..<3, id: \.self) { _ in MetricCardSkeleton() }
            }
            .screenPadding()
        }
        .skeletonLoadingLabel()
    }

    // MARK: - Summary Header Section

    private var insightsSummaryHeaderSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            // The year in review, from 15 December to 31 January (YearReviewLink). Outside the
            // window not even its empty frame, which would take the stack's spacing.
            if YearReviewWindow.year(on: Date()) != nil {
                YearReviewLink()
            }
            summaryStatsGrid
            // How much can go out a day until the next income; a link to how it is reached.
            DailyAllowanceLink(namespace: insightNamespace)
            // Health score card moved into the «Важное сейчас» section (2026-07 UX pass).
        }
        .screenPadding()
        .contentReveal(isReady: !insightsViewModel.isLoading)
    }

    /// Summary detail scoped to one metric. Each stat card gets its own destination so
    /// the screen answers the question the card asked (the whole grid used to be one
    /// link to the same generic overview — and one VoiceOver button).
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

    /// Health score as an insight-style card, navigating to the health detail. Not before
    /// there is income to score: the placeholder would read as "0 / 100, needs attention".
    @ViewBuilder
    private var healthScoreCard: some View {
        if let hs = insightsViewModel.healthScore, hs.isAvailable {
            NavigationLink(value: InsightsPage.healthScore) {
                HealthScoreCardView(score: hs)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("insights.healthScore")
        }
    }

    /// 2×2 grid of summary stat cards: available balance, expenses, income, net flow.
    private var summaryStatsGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: AppSpacing.md),
            GridItem(.flexible(), spacing: AppSpacing.md)
        ]
        let currency = insightsViewModel.baseCurrency
        let netFlow = insightsViewModel.currentBucketNetFlow
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            if !insightsViewModel.currentBucketLabel.isEmpty {
                Text(insightsViewModel.currentBucketLabel)
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
            }
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                // Balance is a point-in-time figure, so it drills into the wealth
                // insight (per-account composition) rather than a period trend.
                statCardLink(.balance) {
                    InsightsStatCard(
                        title: String(localized: "insights.availableBalance"),
                        amount: insightsViewModel.availableBalance,
                        currency: currency,
                        color: insightsViewModel.availableBalance >= 0 ? AppColors.Text.primary : AppColors.Status.negative,
                        trendPoints: insightsViewModel.balanceTrendPoints,
                        trendSeries: .wealth
                    )
                }
                statCardLink(.summary(.netFlow)) {
                    InsightsStatCard(
                        title: String(localized: "insights.netFlow"),
                        amount: netFlow,
                        currency: currency,
                        color: netFlow >= 0 ? AppColors.Text.primary : AppColors.Status.negative,
                        previous: insightsViewModel.previousBucketNetFlow,
                        upIsGood: true,
                        trendPoints: insightsViewModel.periodDataPoints,
                        trendSeries: .cashFlow
                    )
                }
                statCardLink(.summary(.expenses)) {
                    InsightsStatCard(
                        title: String(localized: "insights.expenses"),
                        amount: insightsViewModel.currentBucketExpenses,
                        currency: currency,
                        color: AppColors.Status.negative,
                        previous: insightsViewModel.previousBucketExpenses,
                        upIsGood: false,
                        trendPoints: insightsViewModel.periodDataPoints,
                        trendSeries: .spending
                    )
                }
                statCardLink(.summary(.income)) {
                    InsightsStatCard(
                        title: String(localized: "insights.income"),
                        amount: insightsViewModel.currentBucketIncome,
                        currency: currency,
                        color: AppColors.Status.positive,
                        previous: insightsViewModel.previousBucketIncome,
                        upIsGood: true,
                        trendPoints: insightsViewModel.periodDataPoints,
                        trendSeries: .income
                    )
                }
            }
        }
    }

    /// One tappable stat card. Each card is its own link so VoiceOver announces four
    /// buttons instead of reading the whole grid as a single one.
    private func statCardLink<Label: View>(
        _ page: InsightsPage,
        @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink(value: page) {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        }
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

    // MARK: - Filter Section

    private var insightsFilterSection: some View {
        categoryFilterCarousel
            .contentReveal(isReady: !insightsViewModel.isLoading, delay: 0.05)
    }

    // MARK: - Content Sections

    private var insightsSectionsSection: some View {
        // Note: insightSections is always evaluated (ViewModifier receives content regardless of
        // isLoading). While loading, filteredInsights is empty, so insightSections resolves to
        // the "no insights" empty view — this is discarded in favour of the skeleton. Accepted trade-off.
        insightSections
            // Force the card subtree to rebuild on granularity change. `Insight.==` is id-only
            // (detailData holds non-Hashable Colors) and insight ids are STABLE across
            // granularities — so SwiftUI's ForEach diffing treats a new granularity's cards as
            // unchanged and skips re-rendering, leaving stale data ("shows wrong granularity").
            // Keying by granularity gives the cards fresh identity each switch.
            .id(insightsViewModel.currentGranularity)
            .contentReveal(isReady: !insightsViewModel.isLoading, delay: 0.1)
    }

    // MARK: - Insight Sections

    @ViewBuilder
    private var insightSections: some View {
        let filtered = insightsViewModel.filteredInsights
        // The «Важное» filter also carries the health score card, so it isn't
        // empty just because no critical/warning insights exist right now.
        let urgentHasHealthCard = insightsViewModel.selectedFilter == .urgent
            && insightsViewModel.healthScore?.isAvailable == true

        if filtered.isEmpty && !urgentHasHealthCard {
            EmptyState(
                icon: "chart.line.uptrend.xyaxis",
                title: String(localized: "insights.noInsightsForFilter")
            )
            .padding(.top, AppSpacing.xxxl)

        } else if insightsViewModel.selectedFilter == .all {
            // LazyVStack: defers body evaluation of off-screen sections — prevents simultaneous
            // layout measurement of all 40+ compact Chart views during granularity switch.
            LazyVStack(alignment: .leading, spacing: AppSpacing.xl) {
                urgentSection

                InsightsSectionView(
                    category: .spending,
                    insights: insightsViewModel.spendingInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .income,
                    insights: insightsViewModel.incomeInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .budget,
                    insights: insightsViewModel.budgetInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .recurring,
                    insights: insightsViewModel.recurringInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .cashFlow,
                    insights: insightsViewModel.cashFlowInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .wealth,
                    insights: insightsViewModel.wealthInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .savings,
                    insights: insightsViewModel.savingsInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()

                InsightsSectionView(
                    category: .forecasting,
                    insights: insightsViewModel.forecastingInsights,
                    currency: insightsViewModel.baseCurrency,
                    namespace: insightNamespace,
                    granularity: insightsViewModel.currentGranularity
                )
                .screenPadding()
            }

        } else {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                // «Важное» filter leads with the health score card (it lives in
                // the urgent section of the unfiltered feed).
                if insightsViewModel.selectedFilter == .urgent {
                    healthScoreCard
                }

                ForEach(filtered) { insight in
                    NavigationLink(value: insight) {
                        InsightsCardView(insight: insight)
                            .matchedTransitionSource(id: insight.id, in: insightNamespace)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("insights.card.\(insight.id)")
                }
            }
            .screenPadding()
        }
    }

    // MARK: - Urgent Section

    /// "Важное сейчас" — health score card + cross-section critical/warning
    /// signals surfaced above the category sections. Promoted insights are
    /// excluded from their own sections (see InsightsViewModel.urgentInsights),
    /// so card ids stay unique in the namespace.
    @ViewBuilder
    private var urgentSection: some View {
        let urgent = insightsViewModel.urgentInsights
        if !urgent.isEmpty || insightsViewModel.healthScore?.isAvailable == true {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(
                    String(localized: "insights.urgentNow"),
                    systemImage: "exclamationmark.circle",
                    style: .large
                )

                healthScoreCard

                ForEach(urgent) { insight in
                    NavigationLink(value: insight) {
                        InsightsCardView(insight: insight)
                            .matchedTransitionSource(id: insight.id, in: insightNamespace)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("insights.card.\(insight.id)")
                }
            }
            .screenPadding()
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

/// The pages the feed's own cards open (the health score, the stat cards), as values: their
/// destination is registered on the stack outside the feed a format change rebuilds, so an
/// open one stays. A view link inside the feed closed with it.
enum InsightsPage: Hashable {
    case healthScore
    case summary(SummaryDetailFocus)
    case balance
}

// MARK: - Previews

#Preview("Insights — Loading") {
    let coordinator = AppCoordinator()
    return NavigationStack {
        InsightsView(insightsViewModel: coordinator.insightsViewModel)
            .navigationTitle(String(localized: "insights.title"))
            .navigationBarTitleDisplayMode(.large)
    }
    // DailyAllowanceLink reads the coordinator.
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
