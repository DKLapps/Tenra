//
//  InsightsService.swift
//  Tenra
//
//  Core InsightsService: class declaration, init, public API, granularity API,
//  period data points, category deep dive, and shared helpers accessible to all extensions.
//
//  Domain generators live in:
//    InsightsService+Spending.swift   — momReferenceDate, generateSpendingInsights, generateSpendingSpike, generateCategoryTrend
//    InsightsService+Income.swift     — generateIncomeInsights
//    InsightsService+Budget.swift     — generateBudgetInsights
//    InsightsService+Recurring.swift  — generateRecurringInsights, generateSubscriptionGrowth
//    InsightsService+CashFlow.swift   — generateCashFlowInsightsFromPeriodPoints, everydayMonth, monthlyRecurring
//    InsightsService+Wealth.swift     — generateWealthInsights, generateAccountDormancy
//    InsightsService+Savings.swift    — generateSavingsInsights
//    InsightsService+Forecasting.swift— generateForecastingInsights, generateIncomeSourceBreakdown
//    InsightsService+HealthScore.swift— computeHealthScore
//
//  Performance notes:
//  - Static DateFormatters avoid allocations inside loops
//  - calculateMonthlySummary bypasses global cacheManager cache (avoids cross-filter contamination)
//  - resolveAmount converts tx.amount via the live FX cache (convertSync); on a
//    cross-currency cold-cache miss it SKIPS the tx (0) + flags FX-stale rather
//    than blending account-currency convertedAmount as base (H-7/M-7). See
//    resolveAmountToBase.
//

import CoreData
import Foundation
import SwiftUI
import os

nonisolated final class InsightsService {

    // MARK: - Logger
    // Internal so cross-file extensions can log with `Self.logger`.
    static let logger = Logger(subsystem: "Tenra", category: "InsightsService")

    // MARK: - Dependencies
    // Internal (no `private`) so cross-file extensions can access them directly.

    let filterService: TransactionFilterService
    let queryService: TransactionQueryService
    let budgetService: CategoryBudgetService

    // MARK: - Static formatters (avoid per-call allocation)
    // Internal so cross-file extensions can use `Self.monthYearFormatter` etc.

    static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        // Locale-aware full-month-name template — renders "May 2026" / "май 2026"
        // instead of the previous "MMM yyyy" abbreviation.
        f.locale = .current
        f.dateFormat = DateFormatter.dateFormat(fromTemplate: "MMMMyyyy", options: 0, locale: .current)
            ?? "MMMM yyyy"
        return f
    }()

    static let monthAbbrevFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM"
        f.locale = .current
        return f
    }()

    // MARK: - Init

    init(
        filterService: TransactionFilterService,
        queryService: TransactionQueryService,
        budgetService: CategoryBudgetService
    ) {
        self.filterService = filterService
        self.queryService = queryService
        self.budgetService = budgetService
    }

    // MARK: - Public API

    // MARK: - Period Data Points (monthly granularity for CashFlow insights)

    /// Builds `[PeriodDataPoint]` for the given number of calendar months ending at `anchorDate`.
    /// Builds `[PeriodDataPoint]` for CashFlow insights.
    nonisolated func computeMonthlyPeriodDataPoints(
        transactions: [Transaction],
        months: Int,
        baseCurrency: String,
        cacheManager: TransactionCacheManager, // kept for call-site compatibility; unused inside
        currencyService: TransactionCurrencyService,
        anchorDate: Date? = nil,
        txDateMap: [String: Date]? = nil
    ) -> [PeriodDataPoint] {
        let anchor   = anchorDate ?? Date()
        let calendar = Calendar.current
        var dataPoints: [PeriodDataPoint] = []
        dataPoints.reserveCapacity(months)
        Self.logger.debug("📅 [Insights] Monthly period points — scanning \(transactions.count) tx for \(months) months")

        for i in (0..<months).reversed() {
            guard
                let monthStart = calendar.date(byAdding: .month, value: -i, to: startOfMonth(calendar, for: anchor)),
                let monthEnd   = calendar.date(byAdding: .month, value: 1, to: monthStart)
            else { continue }

            // Use txDateMap fast path (O(1) per tx) when available — avoids `months` O(N)
            // DateFormatter passes (16μs/tx × 19k × 12 = ~3.6s on cold path).
            let monthTx: [Transaction]
            if let txDateMap {
                monthTx = filterService.filterByTimeRange(transactions, start: monthStart, end: monthEnd, txDateMap: txDateMap)
            } else {
                monthTx = filterService.filterByTimeRange(transactions, start: monthStart, end: monthEnd)
            }
            let (inc, exp) = calculateMonthlySummary(
                transactions: monthTx,
                baseCurrency: baseCurrency
            )
            let key   = InsightGranularity.month.groupingKey(for: monthStart)
            let label = Self.monthYearFormatter.string(from: monthStart)
            dataPoints.append(PeriodDataPoint(
                id: key,
                granularity: .month,
                key: key,
                periodStart: monthStart,
                periodEnd: monthEnd,
                label: label,
                income: inc,
                expenses: exp,
                cumulativeBalance: nil
            ))
        }
        return dataPoints
    }

    // MARK: - Category Deep Dive

    /// A category's drill-down for EVERY period in `periodKeys` (chronological — the
    /// periods the paged breakdown steps through), built in one pass over `transactions`
    /// so the deep dive pages between periods without recomputing. Pure and nonisolated:
    /// `InsightsViewModel.categoryDeepDivePages` runs it off the main actor.
    ///
    /// - Realized only (`LedgerPolicyRule.isRealized`) and scoped to `bucket`, like the
    ///   paged breakdown it opens from, so a page's total equals the category row the
    ///   user tapped (even when an income and an expense category share a name).
    /// - Keyed via `categoryKey(for:)`, so the synthetic categories (loan payments,
    ///   deposit interest) drill down into the transactions that make them up.
    /// - `previousTotal` reads the bucket before each period even when it lies outside
    ///   `periodKeys` (the first page, the edge of the 52-week window).
    ///
    /// - Parameters:
    ///   - bucket: `.expense` for spending breakdowns, `.income` for income sources.
    ///   - rates: one FX table for the whole walk (docs/domains/currency.md §RateSnapshot).
    ///   - subcategoryName: transaction id → its (primary) linked subcategory name. The
    ///     link table is the source of truth; the add flow leaves the legacy
    ///     `tx.subcategory` nil, so without it every linked tx lands in "no subcategory".
    nonisolated static func categoryDeepDivePeriods(
        categoryName: String,
        bucket: MoneyBucket,
        transactions: [Transaction],
        granularity: InsightGranularity,
        periodKeys: [String],
        baseCurrency: String,
        rates: RateSnapshot,
        subcategoryName: (String) -> String?
    ) -> [CategoryDeepDivePeriod] {
        let grouping = DeepDiveGrouping.forCategory(categoryName)
        let noSubcategory = String(localized: "insights.noSubcategory")

        // Per period: the category total and its rows. Rows key on the id ALONE — an
        // account renamed between payments must stay one row (duplicate ids also trap
        // the view's id → colour map), shown under its most recent name.
        typealias RowTotal = (name: String, nameDate: String, amount: Double)
        var totalByKey: [String: Double] = [:]
        var rowsByKey: [String: [String: RowTotal]] = [:]
        // Period key per date STRING — many transactions share a date (docs/gotchas.md).
        // Unparseable and not-yet-realized dates are remembered as skipped.
        var keyByDate: [String: String] = [:]
        var skippedDates = Set<String>()
        let keyCalendar = AppCalendar.current

        for tx in transactions {
            guard moneyBucket(tx.type) == bucket, categoryKey(for: tx) == categoryName,
                  !skippedDates.contains(tx.date) else { continue }
            let key: String
            if let cached = keyByDate[tx.date] {
                key = cached
            } else if let date = FastDateParser.date(from: tx.date), LedgerPolicyRule.isRealized(date) {
                key = granularity.groupingKey(for: date, calendar: keyCalendar)
                keyByDate[tx.date] = key
            } else {
                skippedDates.insert(tx.date)
                continue
            }

            let amount = resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
            totalByKey[key, default: 0] += amount

            // Ordinary categories break down by subcategory; the synthetic ones have none
            // and break down by the loan / deposit account behind each transaction. The
            // account groupings key on the account id so the view can attach its logo.
            let rowID: String
            let rowName: String
            switch grouping {
            case .subcategory:
                rowName = subcategoryName(tx.id) ?? tx.subcategory ?? noSubcategory
                rowID = rowName
            case .loanAccount:
                // The loan is the payment's TARGET (source = the bank account paying it).
                rowName = accountLabel(tx.targetAccountName, fallbackFor: tx.type)
                rowID = tx.targetAccountId ?? rowName
            case .depositAccount:
                rowName = accountLabel(tx.accountName, fallbackFor: tx.type)
                rowID = tx.accountId ?? rowName
            }
            var row: RowTotal = rowsByKey[key]?[rowID] ?? (name: rowName, nameDate: tx.date, amount: 0)
            row.amount += amount
            if tx.date >= row.nameDate {
                row.name = rowName
                row.nameDate = tx.date
            }
            rowsByKey[key, default: [:]][rowID] = row
        }

        var labelByKey: [String: String] = [:]
        for key in periodKeys where labelByKey[key] == nil {
            labelByKey[key] = granularity.headingLabel(for: key)
        }

        return periodKeys.map { key -> CategoryDeepDivePeriod in
            let total = totalByKey[key] ?? 0
            let rows = (rowsByKey[key] ?? [:])
                .map { id, row -> CategoryDeepDiveRow in
                    CategoryDeepDiveRow(
                        id: id,
                        name: row.name,
                        amount: row.amount,
                        percentage: total > 0 ? (row.amount / total) * 100 : 0
                    )
                }
                // Name breaks ties so equal rows don't swap places between reloads.
                .sorted { $0.amount != $1.amount ? $0.amount > $1.amount : $0.name < $1.name }
            // `.allTime` is one bucket: its "previous" key is itself — no comparison.
            let previousKey = granularity.previousPeriodKey(before: key)
            let hasPrevious = previousKey != key
            return CategoryDeepDivePeriod(
                id: key,
                label: labelByKey[key] ?? granularity.headingLabel(for: key),
                total: total,
                rows: rows,
                previousLabel: hasPrevious
                    ? (labelByKey[previousKey] ?? granularity.headingLabel(for: previousKey))
                    : nil,
                previousTotal: hasPrevious ? (totalByKey[previousKey] ?? 0) : 0
            )
        }
    }

    // MARK: - Granularity-based API

    /// Generates all insights for a given granularity.
    /// Accepts pre-built `transactions` array — caller builds it once on MainActor.
    /// `sharedInsights` — granularity-independent insights computed once by caller;
    /// when provided, shared generators are skipped and these insights are merged in.
    nonisolated func generateAllInsights(
        granularity: InsightGranularity,
        transactions allTransactions: [Transaction],
        baseCurrency: String,
        cacheManager: TransactionCacheManager,
        currencyService: TransactionCurrencyService,
        snapshot: DataSnapshot,
        firstTransactionDate: Date? = nil,          // hoisted by caller to avoid 5× O(N) re-scan
        preAggregated: PreAggregatedData? = nil,
        sharedInsights: [Insight]? = nil
    ) -> (insights: [Insight], periodPoints: [PeriodDataPoint]) {
        let genStart = ContinuousClock.now
        let hasShared = sharedInsights != nil
        // Pre-parsed date cache from PreAggregatedData
        let dateMap = preAggregated?.txDateMap

        // Determine the date window for this granularity.
        // For .week: last 52 weeks. For .month/.quarter/.year/.allTime: first tx → now (covers all).
        // Use the pre-computed value when provided; fall back to local scan if called standalone.
        let firstDate: Date?
        if let provided = firstTransactionDate {
            firstDate = provided
        } else {
            firstDate = allTransactions
                .compactMap { (dateMap?[$0.date]) ?? FastDateParser.date(from: $0.date) }
                .min()
        }
        let (windowStart, windowEnd) = granularity.dateRange(firstTransactionDate: firstDate, calendar: snapshot.calendar)

        // Non-week granularities cover the full date range (first tx → now).
        // The filter is guaranteed no-op for these — skip the O(N) scan entirely.
        // .week has a 52-week window that genuinely filters out older transactions.
        let windowedTransactions: [Transaction]
        if granularity != .week {
            windowedTransactions = allTransactions
        } else if let map = dateMap {
            windowedTransactions = allTransactions.filter { tx in
                guard let d = map[tx.date], d >= windowStart, d < windowEnd else { return false }
                return true
            }
        } else {
            windowedTransactions = filterService.filterByTimeRange(allTransactions, start: windowStart, end: windowEnd)
        }

        // TimeFilter wrapping the window — passed to generators that use aggregate fetch ranges
        // and the MoM reference date helper.
        let granularityTimeFilter = TimeFilter(preset: .custom, startDate: windowStart, endDate: windowEnd)

        // For non-week granularities, derive income/expenses from PreAggregated totals
        // in O(M) dictionary value iteration instead of O(N) transaction scan with currency conversion.
        // .week still requires per-transaction scan (52-week window != month boundaries).
        let windowedIncome: Double
        let windowedExpenses: Double
        if let preAgg = preAggregated, granularity != .week {
            var totalInc: Double = 0
            var totalExp: Double = 0
            for totals in preAgg.monthlyTotals.values {
                totalInc += totals.income
                totalExp += totals.expenses
            }
            windowedIncome = totalInc
            windowedExpenses = totalExp
        } else {
            let (wi, we) = calculateMonthlySummary(
                transactions: windowedTransactions,
                baseCurrency: baseCurrency,
                txDateMap: dateMap
            )
            windowedIncome = wi
            windowedExpenses = we
        }
        let periodSummary = PeriodSummary(
            totalIncome: windowedIncome,
            totalExpenses: windowedExpenses,
            netFlow: windowedIncome - windowedExpenses
        )

        // For non-week granularities, build period data points from PreAggregated's
        // monthly totals — O(months) lookups instead of O(N) transaction scan with Calendar+currency ops.
        // .week requires per-transaction scan (weekly buckets != monthly resolution).
        let periodPoints: [PeriodDataPoint]
        if let preAgg = preAggregated, granularity != .week {
            periodPoints = computePeriodDataPointsFromPreAggregated(
                preAggregated: preAgg,
                granularity: granularity,
                firstTransactionDate: firstDate,
                calendar: snapshot.calendar
            )
        } else {
            periodPoints = computePeriodDataPoints(
                transactions: allTransactions,
                granularity: granularity,
                baseCurrency: baseCurrency,
                firstTransactionDate: firstDate,
                txDateMap: dateMap,
                calendar: snapshot.calendar
            )
        }

        // Timing — setup (filter + summary + periodPoints)
        let setupDur = genStart.duration(to: .now)
        let setupMs = Int(setupDur.components.seconds * 1000) + Int(setupDur.components.attoseconds / 1_000_000_000_000_000)
        Self.logger.debug("⏱ [Insights] .\(granularity.rawValue, privacy: .public) setup: \(setupMs)ms (filter+summary+pts, shared=\(hasShared))")

        let genPhaseStart = ContinuousClock.now
        var insights: [Insight] = []

        // ── Granularity-DEPENDENT generators (always compute) ──────────────

        // Pass txDateMap to avoid date re-parsing; preAggregated so .allTime uses O(1) categoryTotals lookup
        insights.append(contentsOf: generateSpendingInsights(
            filtered: windowedTransactions,
            allTransactions: allTransactions,
            periodSummary: periodSummary,
            timeFilter: granularityTimeFilter,
            baseCurrency: baseCurrency,
            cacheManager: cacheManager,
            currencyService: currencyService,
            granularity: granularity,
            periodPoints: periodPoints,
            txDateMap: dateMap,
            preAggregated: preAggregated,
            categories: snapshot.categories
        ))
        if let topMerchant = generateTopMerchant(
            transactions: windowedTransactions,
            granularity: granularity,
            periodPoints: periodPoints,
            txDateMap: dateMap,
            baseCurrency: baseCurrency,
            categories: snapshot.categories,
            brands: snapshot.merchantBrands
        ) {
            insights.append(topMerchant)
        }

        insights.append(contentsOf: generateIncomeInsights(
            filtered: windowedTransactions,
            allTransactions: allTransactions,
            periodSummary: periodSummary,
            timeFilter: granularityTimeFilter,
            baseCurrency: baseCurrency,
            cacheManager: cacheManager,
            currencyService: currencyService,
            granularity: granularity,
            periodPoints: periodPoints,
            txDateMap: dateMap
        ))

        // Budget spent covers each budget's own period, not this granularity's window, so
        // the budget insights are the same for every granularity: generated on the first
        // granularity of a refresh, then taken from `sharedInsights`, in this same feed
        // position (the urgent strip keeps array order among equal severities). They
        // used to be recomputed for all five granularities.
        if let sharedInsights {
            insights.append(contentsOf: sharedInsights.filter { Self.budgetInsightIDs.contains($0.id) })
        } else {
            insights.append(contentsOf: generateBudgetInsights(
                transactions: allTransactions,
                baseCurrency: baseCurrency,
                categories: snapshot.categories
            ))
        }

        insights.append(contentsOf: generateRecurringInsights(
            baseCurrency: baseCurrency,
            granularity: granularity,
            recurringSeries: snapshot.recurringSeries,
            categories: snapshot.categories
        ))

        insights.append(contentsOf: generateCashFlowInsightsFromPeriodPoints(
            periodPoints: periodPoints,
            allTransactions: allTransactions,
            granularity: granularity,
            baseCurrency: baseCurrency,
            snapshot: snapshot
        ))

        // Pass accountTransactionCounts to avoid O(N*M) filter loop
        insights.append(contentsOf: generateWealthInsights(
            periodPoints: periodPoints,
            allTransactions: allTransactions,
            granularity: granularity,
            baseCurrency: baseCurrency,
            currencyService: currencyService,
            balanceFor: snapshot.balanceFor,
            accountTransactionCounts: preAggregated?.accountTransactionCounts,
            accounts: snapshot.accounts
        ))
        // Net worth: the same figure in every granularity, its chart over this one's periods.
        if let netWorth = generateNetWorth(snapshot: snapshot, baseCurrency: baseCurrency, granularity: granularity, periodPoints: periodPoints) {
            insights.append(netWorth)
        }

        // SavingsRate now uses the last completed calendar month (see generateSavingsInsights) —
        // granularity-independent. EmergencyFund is shared.
        insights.append(contentsOf: generateSavingsInsights(
            baseCurrency: baseCurrency,
            balanceFor: snapshot.balanceFor,
            accounts: snapshot.accounts,
            transactions: allTransactions,
            preAggregated: preAggregated,
            skipSharedGenerators: hasShared
        ))

        // IncomeSourceBreakdown is granularity-dependent; rest are shared.
        // Pass the WINDOWED set (not the current bucket): the breakdown pages across
        // every period in the window, like topSpendingCategory, and scopes each page
        // itself from `periodPoints`. `dateMap` keeps the per-page bucketing O(1).
        insights.append(contentsOf: generateForecastingInsights(
            allTransactions: allTransactions,
            baseCurrency: baseCurrency,
            snapshot: snapshot,
            filteredTransactions: windowedTransactions,
            preAggregated: preAggregated,
            skipSharedGenerators: hasShared,
            granularity: granularity,
            periodPoints: periodPoints,
            txDateMap: dateMap
        ))

        // ── Granularity-INDEPENDENT generators ─────────────────────────────
        // Compute only on first granularity; subsequent iterations
        // receive pre-computed results via sharedInsights parameter.

        // categoryTrend + subscriptionGrowth are granularity-dependent (lookback scales) —
        // always recompute. The remaining generators are still cached via sharedInsights.
        if let trend = generateCategoryTrend(baseCurrency: baseCurrency, granularity: granularity, transactions: allTransactions, preAggregated: preAggregated) {
            insights.append(trend)
        }
        if let growth = generateSubscriptionGrowth(baseCurrency: baseCurrency, granularity: granularity, recurringSeries: snapshot.recurringSeries, categories: snapshot.categories, transactions: allTransactions, seriesMonthlyEquivalents: preAggregated?.seriesMonthlyEquivalents) {
            insights.append(growth)
        }

        if !hasShared {
            // Spending behavioral
            if let spike = generateSpendingSpike(baseCurrency: baseCurrency, transactions: allTransactions, preAggregated: preAggregated) {
                insights.append(spike)
            }
            if let dormancy = generateAccountDormancy(allTransactions: allTransactions, baseCurrency: baseCurrency, balanceFor: snapshot.balanceFor, preAggregated: preAggregated, accounts: snapshot.accounts) {
                insights.append(dormancy)
            }
            insights.append(contentsOf: generateSubscriptionPriceIncreases(
                recurringSeries: snapshot.recurringSeries,
                categories: snapshot.categories,
                transactions: allTransactions,
                txDateMap: dateMap
            ))
            if let large = generateLargeTransaction(baseCurrency: baseCurrency, transactions: allTransactions, txDateMap: dateMap) {
                insights.append(large)
            }
            if let checkGrowth = generateAverageCheckGrowth(baseCurrency: baseCurrency, transactions: allTransactions, txDateMap: dateMap) {
                insights.append(checkGrowth)
            }
            if let byDay = generateSpendingByDay(
                baseCurrency: baseCurrency,
                transactions: allTransactions,
                categories: snapshot.categories,
                firstTransactionDate: preAggregated?.firstDate ?? firstTransactionDate,
                txDateMap: dateMap
            ) {
                insights.append(byDay)
            }
        } else {
            // Merge pre-computed shared insights (the budget ones already sit in their slot above)
            insights.append(contentsOf: sharedInsights!.filter { !Self.budgetInsightIDs.contains($0.id) })
        }

        // Timing — generators
        let genPhaseDur = genPhaseStart.duration(to: .now)
        let genPhaseMs = Int(genPhaseDur.components.seconds * 1000) + Int(genPhaseDur.components.attoseconds / 1_000_000_000_000_000)
        let totalGenDur = genStart.duration(to: .now)
        let totalGenMs = Int(totalGenDur.components.seconds * 1000) + Int(totalGenDur.components.attoseconds / 1_000_000_000_000_000)
        Self.logger.debug("⏱ [Insights] .\(granularity.rawValue, privacy: .public) generators: \(genPhaseMs)ms, total: \(totalGenMs)ms")

        return (insights, periodPoints)
    }

    /// Computes a specific subset of granularities. Used by progressive loading in InsightsViewModel:
    /// pass 1 computes the priority granularity for immediate display; pass 2 computes the rest.
    /// Builds PreAggregatedData once and passes to all granularity calls.
    /// Computes granularity-independent ("shared") insights on the FIRST granularity,
    /// then reuses them for subsequent granularities — eliminates 4x redundant generator runs.
    ///
    /// Returns: `(results, sharedInsights)` — caller should pass `sharedInsights` from pass 1
    /// into pass 2 via the `sharedInsights` parameter.
    nonisolated func computeGranularities(
        _ granularities: [InsightGranularity],
        transactions allTransactions: [Transaction],
        baseCurrency: String,
        cacheManager: TransactionCacheManager,
        currencyService: TransactionCurrencyService,
        snapshot: DataSnapshot,
        firstTransactionDate: Date?,
        preAggregated: PreAggregatedData? = nil,
        sharedInsights: [Insight]? = nil
    ) -> (results: [InsightGranularity: (insights: [Insight], periodPoints: [PeriodDataPoint])], sharedInsights: [Insight]) {
        // Build PreAggregatedData once — single O(N) pass replaces ~10x O(N) scans per granularity
        let aggregated = preAggregated ?? PreAggregatedData.build(from: allTransactions, baseCurrency: baseCurrency)

        var shared = sharedInsights
        var results: [InsightGranularity: (insights: [Insight], periodPoints: [PeriodDataPoint])] = [:]

        for gran in granularities {
            let result = generateAllInsights(
                granularity: gran,
                transactions: allTransactions,
                baseCurrency: baseCurrency,
                cacheManager: cacheManager,
                currencyService: currencyService,
                snapshot: snapshot,
                firstTransactionDate: aggregated.firstDate ?? firstTransactionDate,
                preAggregated: aggregated,
                sharedInsights: shared
            )

            // After the first granularity, extract shared insights for reuse
            if shared == nil {
                shared = Self.extractSharedInsights(from: result.insights)
                Self.logger.debug("🔗 [Insights] Extracted \(shared?.count ?? 0) shared insights from .\(gran.rawValue, privacy: .public)")
            }

            results[gran] = result
        }

        return (results, shared ?? [])
    }

    // MARK: - Shared Insight Extraction

    /// IDs of granularity-independent insights that produce identical results regardless of
    /// which granularity (week/month/quarter/year/allTime) is being computed.
    /// These are computed once on the first granularity and reused for all subsequent ones.
    private static let sharedInsightIDs: Set<String> = Set([
        "spending_spike",
        "spending_by_day",
        // "subscription_growth" — now granularity-dependent (lookback scales)
        // "balance_runway" — merged into emergency_fund (audit 2026-07)
        "accountDormancy",
        "emergency_fund",
        "spending_forecast",
        "year_over_year",
        "check_growth"
        // "net_worth" — granularity-dependent since its chart (assets phase 3)
    ]).union(budgetInsightIDs)

    /// Ids `generateBudgetInsights` emits. Shared: each budget's spent covers the budget's
    /// own period whatever the granularity. `generateAllInsights` keeps them in their
    /// feed slot when it reuses them, instead of appending them with the other shared ones.
    static let budgetInsightIDs: Set<String> = ["budget_over", "budget_projected_over", "budget_under"]

    /// Per-entity shared insights carry the entity id in their insight id, so
    /// they're matched by prefix rather than exact id.
    private static let sharedInsightIDPrefixes = ["price_increase_", "large_tx_"]

    /// Extracts granularity-independent insights from a full insight array.
    /// `category_trend_*` and `subscription_growth` were removed from the shared
    /// set — they now scale their lookback by granularity and must regenerate.
    static func extractSharedInsights(from insights: [Insight]) -> [Insight] {
        insights.filter { insight in
            sharedInsightIDs.contains(insight.id)
                || sharedInsightIDPrefixes.contains(where: { insight.id.hasPrefix($0) })
        }
    }

    /// Computes all insight granularities in a single call.
    /// Called once from InsightsViewModel.loadInsightsBackground() to replace
    /// the 5-iteration for-loop that caused 5 separate main actor hops.
    nonisolated func computeAllGranularities(
        transactions allTransactions: [Transaction],
        baseCurrency: String,
        cacheManager: TransactionCacheManager,
        currencyService: TransactionCurrencyService,
        snapshot: DataSnapshot,
        firstTransactionDate: Date?,
        preAggregated: PreAggregatedData? = nil
    ) -> (results: [InsightGranularity: (insights: [Insight], periodPoints: [PeriodDataPoint])], sharedInsights: [Insight]) {
        return computeGranularities(
            InsightGranularity.allCases,
            transactions: allTransactions,
            baseCurrency: baseCurrency,
            cacheManager: cacheManager,
            currencyService: currencyService,
            snapshot: snapshot,
            firstTransactionDate: firstTransactionDate,
            preAggregated: preAggregated
        )
    }

    // MARK: - Period Data Points

    /// Groups all transactions into PeriodDataPoint buckets according to granularity.
    nonisolated func computePeriodDataPoints(
        transactions: [Transaction],
        granularity: InsightGranularity,
        baseCurrency: String,
        firstTransactionDate: Date? = nil,
        txDateMap: [String: Date]? = nil,
        calendar: Calendar = AppCalendar.current
    ) -> [PeriodDataPoint] {
        // Determine data window.
        //
        // The fallback below used to parse `$0.date` ("yyyy-MM-dd") with
        // `Self.yearMonthFormatter` ("yyyy-MM"), which returns nil for every full date
        // string — so `compactMap` dropped everything, `.min()` was nil, and this always
        // collapsed to `?? Date()`. Unreachable in production (the only caller passes a
        // non-nil `firstTransactionDate`, which short-circuits the chain), but it made the
        // parameter's default value silently useless. FastDateParser resolves the real
        // earliest transaction date, which is what this expression always intended.
        let firstDate = firstTransactionDate
            ?? transactions.compactMap { (txDateMap?[$0.date]) ?? FastDateParser.date(from: $0.date) }.min()
            ?? Date()
        let (windowStart, windowEnd) = granularity.dateRange(firstTransactionDate: firstDate, calendar: calendar)

        // All transactions are in memory — direct scan for all granularities.
        guard !transactions.isEmpty else { return [] }

        // Build ordered list of all keys in this window
        var orderedKeys: [String] = []
        var keySet = Set<String>()
        var cursor = windowStart
        while cursor < windowEnd {
            let key = granularity.groupingKey(for: cursor, calendar: calendar)
            if !keySet.contains(key) {
                orderedKeys.append(key)
                keySet.insert(key)
            }
            // Advance cursor by one unit
            switch granularity {
            case .week:    cursor = calendar.date(byAdding: .weekOfYear, value: 1, to: cursor) ?? windowEnd
            case .month:   cursor = calendar.date(byAdding: .month, value: 1, to: cursor) ?? windowEnd
            case .quarter: cursor = calendar.date(byAdding: .month, value: 3, to: cursor) ?? windowEnd
            case .year:    cursor = calendar.date(byAdding: .year, value: 1, to: cursor) ?? windowEnd
            case .allTime: cursor = windowEnd
            }
        }

        // Aggregate transactions into buckets
        var incomeByKey = [String: Double]()
        var expensesByKey = [String: Double]()

        for tx in transactions {
            // Use pre-parsed date when available (O(1) lookup vs O(DateFormatter))
            let txDate: Date?
            if let map = txDateMap {
                txDate = map[tx.date]
            } else {
                txDate = FastDateParser.date(from: tx.date)
            }
            // Realized period totals exclude future-dated tx (consistent with the
            // pre-aggregated path and calculateMonthlySummary).
            guard let date = txDate, date >= windowStart, date < windowEnd,
                  LedgerPolicyRule.isRealized(date) else { continue }
            let key = granularity.groupingKey(for: date, calendar: calendar)
            let amount = resolveAmount(tx, baseCurrency: baseCurrency)
            switch Self.moneyBucket(tx.type) {
            case .income:  incomeByKey[key, default: 0] += amount
            case .expense: expensesByKey[key, default: 0] += amount
            case .none:    break
            }
        }

        // Build result array in chronological order
        return orderedKeys.map { key in
            // "All time" starts with the first record, not in `distantPast`.
            let periodStart = granularity == .allTime ? windowStart : granularity.periodStart(for: key, calendar: calendar)
            let periodEnd: Date
            switch granularity {
            case .week:    periodEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: periodStart) ?? periodStart
            case .month:   periodEnd = calendar.date(byAdding: .month, value: 1, to: periodStart) ?? periodStart
            case .quarter: periodEnd = calendar.date(byAdding: .month, value: 3, to: periodStart) ?? periodStart
            case .year:    periodEnd = calendar.date(byAdding: .year, value: 1, to: periodStart) ?? periodStart
            case .allTime: periodEnd = windowEnd
            }
            return PeriodDataPoint(
                id: key,
                granularity: granularity,
                key: key,
                periodStart: periodStart,
                periodEnd: periodEnd,
                label: granularity.periodLabel(for: key, calendar: calendar),
                income: incomeByKey[key] ?? 0,
                expenses: expensesByKey[key] ?? 0,
                cumulativeBalance: nil
            )
        }
    }

    // MARK: - Period Data Points from PreAggregated

    /// Builds period data points from PreAggregatedData's monthly totals.
    /// O(M) dictionary lookups (M = months in window) instead of O(N) transaction scans.
    /// For .month: direct 1:1 mapping (MonthKey → PeriodDataPoint).
    /// For .quarter/.year: aggregates 3/12 monthly totals per period.
    /// For .allTime: aggregates all monthly totals into one point.
    /// .week MUST NOT use this (weekly resolution ≠ monthly) — caller checks granularity.
    /// Internal (not private): InsightsViewModel calls it directly to build .month
    /// points for the early health-score publish (phase 1), guaranteeing parity with
    /// the points phase 2 later computes for the .month granularity.
    nonisolated func computePeriodDataPointsFromPreAggregated(
        preAggregated: PreAggregatedData,
        granularity: InsightGranularity,
        firstTransactionDate: Date?,
        calendar: Calendar = AppCalendar.current
    ) -> [PeriodDataPoint] {
        let firstDate = firstTransactionDate ?? preAggregated.firstDate ?? Date()
        let (windowStart, windowEnd) = granularity.dateRange(firstTransactionDate: firstDate, calendar: calendar)

        // Build ordered period keys (same key-building logic as computePeriodDataPoints)
        var orderedKeys: [String] = []
        var keySet = Set<String>()
        var cursor = windowStart
        while cursor < windowEnd {
            let key = granularity.groupingKey(for: cursor, calendar: calendar)
            if !keySet.contains(key) {
                orderedKeys.append(key)
                keySet.insert(key)
            }
            switch granularity {
            case .week:    cursor = calendar.date(byAdding: .weekOfYear, value: 1, to: cursor) ?? windowEnd
            case .month:   cursor = calendar.date(byAdding: .month, value: 1, to: cursor) ?? windowEnd
            case .quarter: cursor = calendar.date(byAdding: .month, value: 3, to: cursor) ?? windowEnd
            case .year:    cursor = calendar.date(byAdding: .year, value: 1, to: cursor) ?? windowEnd
            case .allTime: cursor = windowEnd
            }
        }

        return orderedKeys.map { key in
            // "All time" starts with the first record: `distantPast` divided its daily average by
            // two thousand years.
            let periodStart = granularity == .allTime ? windowStart : granularity.periodStart(for: key, calendar: calendar)
            let periodEnd: Date
            switch granularity {
            case .week:    periodEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: periodStart) ?? periodStart
            case .month:   periodEnd = calendar.date(byAdding: .month, value: 1, to: periodStart) ?? periodStart
            case .quarter: periodEnd = calendar.date(byAdding: .month, value: 3, to: periodStart) ?? periodStart
            case .year:    periodEnd = calendar.date(byAdding: .year, value: 1, to: periodStart) ?? periodStart
            case .allTime: periodEnd = windowEnd
            }

            // Sum monthly totals within [periodStart, periodEnd) — O(months_in_period) lookups
            let monthTotals = preAggregated.monthlyTotalsInRange(from: periodStart, to: periodEnd)
            let income = monthTotals.reduce(0.0) { $0 + $1.totalIncome }
            let expenses = monthTotals.reduce(0.0) { $0 + $1.totalExpenses }

            return PeriodDataPoint(
                id: key,
                granularity: granularity,
                key: key,
                periodStart: periodStart,
                periodEnd: periodEnd,
                label: granularity.periodLabel(for: key, calendar: calendar),
                income: income,
                expenses: expenses,
                cumulativeBalance: nil
            )
        }
    }

    // MARK: - Shared Helpers
    // Internal (no `private`) so cross-file extensions can call them.

    /// Lightweight summary value type used internally to avoid constructing the full `Summary` model.
    struct PeriodSummary {
        let totalIncome: Double
        let totalExpenses: Double
        let netFlow: Double
    }

    /// Snapshot of all MainActor-isolated data, captured once before background computation.
    /// Eliminates 30+ direct `transactionStore` accesses across extension files,
    /// enabling InsightsService to run fully off the main thread.
    struct DataSnapshot: Sendable {
        let transactions: [Transaction]
        let categories: [CustomCategory]
        let recurringSeries: [RecurringSeries]
        let accounts: [Account]
        let balanceFor: @Sendable (String) -> Double
        /// Loans paid from an account outside the total balance (CountedMoney): the month's forecast
        /// does not wait for their payment. `transactions` and `recurringSeries` are already filtered.
        var loansPaidElsewhere: Set<String> = []
        /// Net worth's parts kept outside the accounts (assets, personal debts), read on the
        /// main actor (`InsightsViewModel.netWorthHoldings`).
        var netWorthHoldings: NetWorthCalculator.Holdings = .empty
        /// The points merged into brands and the operations linked to a merchant by hand
        /// (MerchantGroupStore), for the top merchant.
        var merchantBrands: MerchantBrands = .none
        /// The pass's calendar, taken once when the snapshot is made: every week the pass builds
        /// starts on its first weekday, even if Settings › Dates and amounts changes it mid-pass.
        var calendar: Calendar = AppCalendar.current
    }

    /// An amount in `currency` in the base currency, at the cached rates; a cold cache leaves it
    /// as it is.
    nonisolated static func toBase(_ amount: Double, currency: String, baseCurrency: String) -> Double {
        guard currency != baseCurrency else { return amount }
        return CurrencyConverter.convertSync(amount: amount, from: currency, to: baseCurrency) ?? amount
    }

    /// An account's balance in the base currency. `DataSnapshot.balanceFor` gives each account's
    /// balance in its own currency (BalanceCoordinator), so a sum across accounts converts each
    /// one first: a dollar account would otherwise add its dollars to tenge.
    nonisolated static func baseBalance(of account: Account, balanceFor: (String) -> Double, baseCurrency: String) -> Double {
        toBase(balanceFor(account.id), currency: account.currency, baseCurrency: baseCurrency)
    }

    // MARK: - In-Memory Aggregate Helpers

    /// Monthly income/expense totals computed from in-memory transactions.
    struct InMemoryMonthlyTotal {
        let year: Int
        let month: Int
        let totalIncome: Double
        let totalExpenses: Double
        var netFlow: Double { totalIncome - totalExpenses }
        var label: String {
            guard let date = Calendar.current.date(
                from: DateComponents(year: year, month: month, day: 1)
            ) else { return "\(month)/\(year)" }
            return InsightsService.monthYearFormatter.string(from: date)
        }
    }

    /// Per-category expense totals for a specific (year, month) computed from in-memory transactions.
    struct InMemoryCategoryMonthTotal {
        let categoryName: String
        let year: Int
        let month: Int
        let totalExpenses: Double
    }

    /// Groups transactions by (year, month) and returns income/expense totals sorted chronologically.
    /// Replaces MonthlyAggregateService.fetchRange().
    static func computeMonthlyTotals(
        from transactions: [Transaction],
        from startDate: Date,
        to endDate: Date,
        baseCurrency: String
    ) -> [InMemoryMonthlyTotal] {
        let calendar = Calendar.current
        struct Key: Hashable { let year: Int; let month: Int }
        var acc: [Key: (income: Double, expenses: Double)] = [:]

        for tx in transactions {
            let bucket = moneyBucket(tx.type)
            guard bucket != .none else { continue }
            guard let txDate = FastDateParser.date(from: tx.date),
                  txDate >= startDate, txDate < endDate else { continue }
            let comps = calendar.dateComponents([.year, .month], from: txDate)
            guard let year = comps.year, let month = comps.month else { continue }
            let key = Key(year: year, month: month)
            let amount = resolveAmountStatic(tx, baseCurrency: baseCurrency)
            switch bucket {
            case .income:  acc[key, default: (0, 0)].income += amount
            case .expense: acc[key, default: (0, 0)].expenses += amount
            case .none:    break
            }
        }

        return acc.map { key, val in
            InMemoryMonthlyTotal(year: key.year, month: key.month, totalIncome: val.income, totalExpenses: val.expenses)
        }
        .sorted { $0.year != $1.year ? $0.year < $1.year : $0.month < $1.month }
    }

    /// Returns monthly totals for the last `n` months ending at `anchor`.
    /// Equivalent to MonthlyAggregateService.fetchLast(_:anchor:currency:).
    static func computeLastMonthlyTotals(
        _ months: Int,
        from transactions: [Transaction],
        anchor: Date = Date(),
        baseCurrency: String
    ) -> [InMemoryMonthlyTotal] {
        let calendar = Calendar.current
        let anchorMonthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: anchor)
        ) ?? anchor
        guard
            let startDate = calendar.date(byAdding: .month, value: -(months - 1), to: anchorMonthStart),
            let endDateExclusive = calendar.date(byAdding: .month, value: 1, to: anchorMonthStart)
        else { return [] }
        return computeMonthlyTotals(from: transactions, from: startDate, to: endDateExclusive, baseCurrency: baseCurrency)
    }

    /// Totals of the last `count` calendar months that are over and were recorded from their first
    /// day: the month `now` is in is left out (its salary or rent may still be to come), and so is
    /// the month of the first record unless that record is on the 1st. What an average of "an
    /// ordinary month" is taken over, so the figure does not move while a month runs. Empty until
    /// there is one such month with records.
    static func fullMonthTotals(
        _ count: Int,
        transactions: [Transaction],
        preAggregated: PreAggregatedData?,
        baseCurrency: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [InMemoryMonthlyTotal] {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let lastMonth = calendar.date(byAdding: .month, value: -1, to: thisMonth),
              let firstRecord = preAggregated?.firstDate ?? firstRecordDate(in: transactions) else { return [] }
        let totals = preAggregated?.lastMonthlyTotals(count, anchor: lastMonth)
            ?? computeLastMonthlyTotals(count, from: transactions, anchor: lastMonth, baseCurrency: baseCurrency)
        return totals.filter { total in
            guard let start = calendar.date(from: DateComponents(year: total.year, month: total.month, day: 1)) else { return false }
            return firstRecord <= start
        }
    }

    /// The day of the earliest record. Stored days sort as text, so one date is parsed.
    static func firstRecordDate(in transactions: [Transaction]) -> Date? {
        transactions.lazy.map(\.date).filter { !$0.isEmpty }.min().flatMap(FastDateParser.date(from:))
    }

    /// Groups expense transactions by (category, year, month) and returns totals sorted chronologically.
    /// Replaces CategoryAggregateService.fetchRange().
    static func computeCategoryMonthTotals(
        from transactions: [Transaction],
        from startDate: Date,
        to endDate: Date,
        baseCurrency: String
    ) -> [InMemoryCategoryMonthTotal] {
        let calendar = Calendar.current
        struct Key: Hashable { let category: String; let year: Int; let month: Int }
        var acc: [Key: Double] = [:]

        for tx in transactions {
            guard moneyBucket(tx.type) == .expense else { continue }
            let categoryKey = categoryKey(for: tx)
            guard !categoryKey.isEmpty else { continue }
            guard let txDate = FastDateParser.date(from: tx.date),
                  txDate >= startDate, txDate < endDate else { continue }
            let comps = calendar.dateComponents([.year, .month], from: txDate)
            guard let year = comps.year, let month = comps.month else { continue }
            let key = Key(category: categoryKey, year: year, month: month)
            acc[key, default: 0] += resolveAmountStatic(tx, baseCurrency: baseCurrency)
        }

        return acc.map { key, expenses in
            InMemoryCategoryMonthTotal(categoryName: key.category, year: key.year, month: key.month, totalExpenses: expenses)
        }
        .sorted { $0.year != $1.year ? $0.year < $1.year : $0.month < $1.month }
    }

    // MARK: - PreAggregatedData — Single O(N) Pass

    /// Pre-aggregated monthly and category-monthly totals built from a single O(N) pass.
    /// Each generator calls O(M) dictionary lookups (M = months) instead of O(N).
    ///
    /// Usage: build once via `PreAggregatedData.build(from:baseCurrency:)` before the generator loop,
    /// then pass to generators. Each generator calls O(M) dictionary lookups (M = months) instead of O(N).
    struct PreAggregatedData: Sendable {
        struct MonthKey: Hashable, Sendable {
            let year: Int
            let month: Int
        }
        struct CategoryMonthKey: Hashable, Sendable {
            let category: String
            let year: Int
            let month: Int
        }
        struct MonthTotals: Sendable {
            var income: Double
            var expenses: Double
            var netFlow: Double { income - expenses }
        }

        let monthlyTotals: [MonthKey: MonthTotals]
        let categoryMonthExpenses: [CategoryMonthKey: Double]
        let firstDate: Date?
        let lastDate: Date?
        /// Pre-parsed date strings -> Date. Keyed by date STRING (not tx.id)
        /// since many transactions share the same date.
        /// Eliminates O(DateFormatter) re-parsing across all generators.
        let txDateMap: [String: Date]
        /// Pre-computed per-account transaction counts. O(1) lookup replaces
        /// O(N*M) allTransactions.filter { $0.accountId == id }.count in wealth generator.
        let accountTransactionCounts: [String: Int]
        /// Pre-computed last transaction date per account. O(1) lookup replaces
        /// O(N) DateFormatter loop in generateAccountDormancy. Money coming in counts too: a
        /// transfer or a top-up moves the account it goes to (`targetAccountId`).
        let lastAccountDates: [String: Date]
        /// Total expense per category across ALL transactions. O(1) lookup
        /// for .allTime generator — replaces O(N) Dictionary(grouping:) + map { resolveAmount }.
        let categoryTotals: [String: Double]
        /// Pre-computed monthly equivalent per recurring series id, in `baseCurrency`.
        /// Built when `recurringSeries` is passed to `build`. Empty otherwise — callers
        /// then fall back to `seriesMonthlyEquivalent(_:baseCurrency:)`.
        /// Eliminates N×CurrencyConverter.convertSync calls in HealthScore / Recurring /
        /// Forecasting generators (each runs on every insights recompute).
        let seriesMonthlyEquivalents: [String: Double]
        /// True when at least one cross-currency tx could not be converted to
        /// `baseCurrency` because the FX cache was cold during `build`. Those tx are
        /// EXCLUDED from the money totals (never blended as the wrong unit, CLAUDE.md ⚠️ #6).
        /// The consuming Insights computation must recompute once rates land — M-9 wires
        /// CurrencyRatesNotifier.version → InsightsViewModel.invalidateAndRecompute() so it does.
        let fxStale: Bool

        // MARK: Helpers (O(M) dictionary lookups, not O(N) scans)

        /// Returns monthly totals within a date range, sorted chronologically.
        func monthlyTotalsInRange(from start: Date, to end: Date) -> [InMemoryMonthlyTotal] {
            let calendar = Calendar.current
            var results: [InMemoryMonthlyTotal] = []
            var cursor = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) ?? start
            while cursor < end {
                let comps = calendar.dateComponents([.year, .month], from: cursor)
                guard let year = comps.year, let month = comps.month else { break }
                let key = MonthKey(year: year, month: month)
                if let totals = monthlyTotals[key] {
                    results.append(InMemoryMonthlyTotal(
                        year: year, month: month,
                        totalIncome: totals.income, totalExpenses: totals.expenses
                    ))
                }
                guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
                cursor = next
            }
            return results
        }

        /// Returns monthly totals for the last `n` months ending at `anchor`.
        func lastMonthlyTotals(_ months: Int, anchor: Date = Date()) -> [InMemoryMonthlyTotal] {
            let calendar = Calendar.current
            let anchorMonthStart = calendar.date(
                from: calendar.dateComponents([.year, .month], from: anchor)
            ) ?? anchor
            guard let startDate = calendar.date(byAdding: .month, value: -(months - 1), to: anchorMonthStart),
                  let endDateExclusive = calendar.date(byAdding: .month, value: 1, to: anchorMonthStart)
            else { return [] }
            return monthlyTotalsInRange(from: startDate, to: endDateExclusive)
        }

        /// Returns category-monthly expense totals within a date range, sorted chronologically.
        func categoryMonthTotalsInRange(from start: Date, to end: Date) -> [InMemoryCategoryMonthTotal] {
            let calendar = Calendar.current
            var categorySet = Set<String>()
            for key in categoryMonthExpenses.keys { categorySet.insert(key.category) }
            var results: [InMemoryCategoryMonthTotal] = []
            var cursor = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) ?? start
            while cursor < end {
                let comps = calendar.dateComponents([.year, .month], from: cursor)
                guard let year = comps.year, let month = comps.month else { break }
                for category in categorySet {
                    let key = CategoryMonthKey(category: category, year: year, month: month)
                    if let expenses = categoryMonthExpenses[key] {
                        results.append(InMemoryCategoryMonthTotal(
                            categoryName: category, year: year, month: month, totalExpenses: expenses
                        ))
                    }
                }
                guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
                cursor = next
            }
            return results.sorted { $0.year != $1.year ? $0.year < $1.year : $0.month < $1.month }
        }

        // MARK: Builder

        static func build(
            from transactions: [Transaction],
            baseCurrency: String,
            recurringSeries: [RecurringSeries] = []
        ) -> PreAggregatedData {
            let calendar = Calendar.current
            var monthly = [MonthKey: MonthTotals]()
            var categoryMonth = [CategoryMonthKey: Double]()
            var firstDate: Date?
            var lastDate: Date?
            var dateMap = [String: Date]()
            var accountCounts = [String: Int]()
            var lastAccountDates = [String: Date]()
            var categoryTotals = [String: Double]()
            var fxStale = false

            for tx in transactions {
                // Cache date parsing — each unique date string parsed exactly once
                let txDate: Date
                if let cached = dateMap[tx.date] {
                    txDate = cached
                } else if let parsed = FastDateParser.date(from: tx.date) {
                    dateMap[tx.date] = parsed
                    txDate = parsed
                } else {
                    continue
                }

                if firstDate == nil || txDate < firstDate! { firstDate = txDate }
                if lastDate == nil || txDate > lastDate! { lastDate = txDate }

                // Count transactions per account and track last transaction date (for dormancy detection)
                if let accountId = tx.accountId, !accountId.isEmpty {
                    accountCounts[accountId, default: 0] += 1
                    lastAccountDates[accountId] = max(lastAccountDates[accountId] ?? txDate, txDate)
                }
                if let targetId = tx.targetAccountId, !targetId.isEmpty {
                    lastAccountDates[targetId] = max(lastAccountDates[targetId] ?? txDate, txDate)
                }

                let bucket = InsightsService.moneyBucket(tx.type)
                guard bucket != .none else { continue }
                // Realized money totals exclude future-dated tx (incl. generated recurring),
                // matching balance/aggregates. Projections add future explicitly elsewhere
                // (e.g. CashFlow recurringNet), so they must not be folded in here.
                // Structural fields above (txDateMap, account counts, first/last date) keep all tx.
                guard LedgerPolicyRule.isRealized(txDate) else { continue }
                let comps = calendar.dateComponents([.year, .month], from: txDate)
                guard let year = comps.year, let month = comps.month else { continue }
                let monthKey = MonthKey(year: year, month: month)
                let resolved = resolveAmountToBase(tx, baseCurrency: baseCurrency)
                if resolved.usedStaleFallback { fxStale = true }
                let amount = resolved.amount

                switch bucket {
                case .income:
                    monthly[monthKey, default: MonthTotals(income: 0, expenses: 0)].income += amount
                case .expense:
                    monthly[monthKey, default: MonthTotals(income: 0, expenses: 0)].expenses += amount
                    let categoryKey = InsightsService.categoryKey(for: tx)
                    if !categoryKey.isEmpty {
                        let catKey = CategoryMonthKey(category: categoryKey, year: year, month: month)
                        categoryMonth[catKey, default: 0] += amount
                        // Accumulate all-time category total (piggyback on existing loop)
                        categoryTotals[categoryKey, default: 0] += amount
                    }
                case .none: break
                }
            }

            // Pre-compute monthly equivalent per recurring series. CurrencyConverter.convertSync
            // is called O(K) times here (K = recurring series count, typically 5–30) instead
            // of K × G times across G generators (HealthScore + Recurring + Forecasting).
            var seriesMonthly = [String: Double]()
            seriesMonthly.reserveCapacity(recurringSeries.count)
            for series in recurringSeries {
                seriesMonthly[series.id] = InsightsService.computeSeriesMonthlyEquivalent(series, baseCurrency: baseCurrency)
            }

            return PreAggregatedData(
                monthlyTotals: monthly,
                categoryMonthExpenses: categoryMonth,
                firstDate: firstDate,
                lastDate: lastDate,
                txDateMap: dateMap,
                accountTransactionCounts: accountCounts,
                lastAccountDates: lastAccountDates,
                categoryTotals: categoryTotals,
                seriesMonthlyEquivalents: seriesMonthly,
                fxStale: fxStale
            )
        }
    }

    // MARK: - Money Bucket Classification

    /// Which money bucket a transaction falls into for Insights aggregation.
    enum MoneyBucket {
        case income
        case expense
        /// Outside income/expense math (internal transfers, deposit principal moves).
        case none
    }

    /// THE type-classification rule for every Insights aggregation.
    ///
    /// Delegates to `TransactionType.summaryContribution` — the same rule the Home and
    /// History summary cards use (CLAUDE.md ⚠️ #11) — so loan payments count as expense
    /// and deposit interest accrual as income here too. Insights used to run its own
    /// `switch tx.type` matching only `.income`/`.expense`, which silently dropped both
    /// from every total, chart and derived metric (savings rate, health score, forecast).
    ///
    /// Realized-vs-future is NOT decided here: each call site keeps its own
    /// `LedgerPolicyRule.isRealized` gate, so this always asks for the realized rule.
    nonisolated static func moneyBucket(_ type: TransactionType) -> MoneyBucket {
        switch type.summaryContribution(isFuture: false) {
        case .income:  return .income
        case .expense: return .expense
        case .internalTransfer, .plannedExpense, .ignored: return .none
        }
    }

    /// Category key a transaction is grouped under in Insights breakdowns.
    ///
    /// Loan payments carry an empty `category` (the UI infers their label from the type)
    /// and interest accruals carry a *localized* one, so both map to locale-independent
    /// synthetic keys. Without them loan payments would land in the expense total but
    /// vanish from the category breakdown (per-category sum ≠ total), and interest would
    /// split into a new income source on every locale change.
    ///
    /// Loan payments map to the synthetic key even when the user tagged one with a real
    /// category: `TransactionStore`'s category aggregates count `expenseAmount` for
    /// `type == .expense` only (rule C-6), so folding a loan payment into a user category
    /// here would make the Insights budget figures disagree with the Categories screen.
    nonisolated static func categoryKey(for tx: Transaction) -> String {
        switch tx.type {
        case .loanPayment, .loanEarlyRepayment:
            return TransactionType.loanPaymentCategoryName
        case .depositInterestAccrual:
            return TransactionType.depositInterestCategoryName
        default:
            return tx.category
        }
    }

    /// User-facing label for a breakdown/spike category key. Maps the technical
    /// synthetic keys to their localized labels; user categories pass through.
    nonisolated static func categoryLabel(for key: String) -> String {
        switch key {
        case TransactionType.loanPaymentCategoryName:
            return CategoryDisplay.displayName(for: key, type: .loanPayment)
        case TransactionType.depositInterestCategoryName:
            return CategoryDisplay.displayName(for: key, type: .depositInterestAccrual)
        default:
            return key
        }
    }

    /// Icon + tint for the synthetic categories, which have no `CustomCategory` to read
    /// a style from. Mirrors `CategoryStyleCache.systemTypeStyle` so a loan payment looks
    /// the same in Insights as it does in the transaction list. `nil` for user categories.
    nonisolated static func syntheticCategoryStyle(for key: String) -> (icon: IconSource, color: Color)? {
        switch key {
        case TransactionType.loanPaymentCategoryName:
            return (.sfSymbol("creditcard.fill"), TransactionDisplayHelper.loanPaymentColor)
        case TransactionType.depositInterestCategoryName:
            return (.sfSymbol("percent"), Color.income)
        default:
            return nil
        }
    }

    /// Grouping applied when drilling into a category. The synthetic categories have no
    /// subcategories — a loan payment breaks down by *which loan* it repaid, an interest
    /// accrual by *which deposit* paid it.
    enum DeepDiveGrouping {
        case subcategory
        /// Group by the loan account the payment went to (`targetAccountName`).
        case loanAccount
        /// Group by the deposit account the interest was posted on (`accountName`).
        case depositAccount

        /// `true` when rows are accounts (loans / deposits) rather than subcategory names —
        /// the view then renders each row's account logo instead of a colour dot.
        var groupsByAccount: Bool { self != .subcategory }

        nonisolated static func forCategory(_ key: String) -> DeepDiveGrouping {
            switch key {
            case TransactionType.loanPaymentCategoryName:     return .loanAccount
            case TransactionType.depositInterestCategoryName: return .depositAccount
            default:                                          return .subcategory
            }
        }
    }

    /// Walks `points` backwards from a known end balance to fill in `cumulativeBalance`
    /// per period — the running-wealth series.
    ///
    /// THE single derivation: the wealth insight and the Insights balance card must plot
    /// the same line, and both start from the same "balance now" figure (non-loan,
    /// `includeInBalance` accounts) minus the net flows since.
    nonisolated static func cumulativeBalancePoints(
        _ points: [PeriodDataPoint],
        endingBalance: Double
    ) -> [PeriodDataPoint] {
        var running = endingBalance - points.reduce(0.0) { $0 + $1.netFlow }
        return points.map { point in
            running += point.netFlow
            return PeriodDataPoint(
                id: point.id,
                granularity: point.granularity,
                key: point.key,
                periodStart: point.periodStart,
                periodEnd: point.periodEnd,
                label: point.label,
                income: point.income,
                expenses: point.expenses,
                cumulativeBalance: running
            )
        }
    }

    /// Display label for an account-grouped deep-dive row. Falls back to the transaction
    /// type's own label ("Платёж по кредиту") when the denormalized account name is missing.
    nonisolated static func accountLabel(_ name: String?, fallbackFor type: TransactionType) -> String {
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? CategoryDisplay.displayName(for: "", type: type) : trimmed
    }

    /// Result of resolving a transaction amount into `baseCurrency`.
    /// Mirrors `CategoryBudgetCurrency.ConversionResult` so the Insights snapshot
    /// path applies the SAME unit-safety rule as the store aggregate path.
    struct ResolvedAmount {
        /// Amount in `baseCurrency`. `0` when the rate cache is cold for a
        /// cross-currency tx (the tx is SKIPPED, never blended as the wrong unit).
        let amount: Double
        /// True when a cross-currency rate was unavailable. The consuming snapshot
        /// must be marked FX-stale and recomputed on the next FX-version bump
        /// (M-9 unified that trigger via CurrencyRatesNotifier → invalidateAndRecompute).
        let usedStaleFallback: Bool
    }

    /// THE single Insights amount resolver: converts `tx.amount` from `tx.currency`
    /// into `baseCurrency` via the live FX cache.
    ///
    /// ⚠️ On a cross-currency `convertSync` miss it returns `amount: 0` + `usedStaleFallback: true`
    /// — it does NOT fall back to `tx.convertedAmount` (which is denominated in the
    /// *account* currency, CLAUDE.md ⚠️ #6). Summing account-currency values as
    /// base currency produces a wrong-unit total (e.g. $20 + $100 = "120 KZT").
    /// Skipping the tx keeps the cold-cache total unit-correct (under-counts only
    /// the unconvertible rows) until rates land and the snapshot is rebuilt.
    static func resolveAmountToBase(_ tx: Transaction, baseCurrency: String) -> ResolvedAmount {
        guard tx.currency != baseCurrency else {
            return ResolvedAmount(amount: tx.amount, usedStaleFallback: false)
        }
        if let fx = CurrencyConverter.convertSync(amount: tx.amount, from: tx.currency, to: baseCurrency) {
            return ResolvedAmount(amount: fx, usedStaleFallback: false)
        }
        // Cold cache, cross-currency: skip (0) and flag stale. Never blend the
        // account-currency convertedAmount into a base-currency total.
        return ResolvedAmount(amount: 0, usedStaleFallback: true)
    }

    /// `resolveAmountToBase` against a pinned rate table, for walks over many
    /// transactions (docs/domains/currency.md §RateSnapshot). Same skip-and-flag rule.
    nonisolated static func resolveAmountToBase(
        _ tx: Transaction,
        baseCurrency: String,
        rates: RateSnapshot
    ) -> ResolvedAmount {
        guard tx.currency != baseCurrency else {
            return ResolvedAmount(amount: tx.amount, usedStaleFallback: false)
        }
        if let fx = rates.convert(tx.amount, from: tx.currency, to: baseCurrency) {
            return ResolvedAmount(amount: fx, usedStaleFallback: false)
        }
        return ResolvedAmount(amount: 0, usedStaleFallback: true)
    }

    /// Income and expenses of the previous period up to the same day as today
    /// (`InsightGranularity.previousPeriodToDate`), in the base currency: what the current
    /// period's totals are compared with. Zeros for `.allTime`.
    nonisolated static func previousTotalsToDate(
        _ granularity: InsightGranularity,
        transactions: [Transaction],
        baseCurrency: String,
        now: Date = Date()
    ) -> (income: Double, expenses: Double) {
        guard let window = granularity.previousPeriodToDate(now: now) else { return (0, 0) }
        // Stored days sort as text, so the walk parses no dates.
        let first = DateFormatters.dateFormatter.string(from: window.start)
        let end = DateFormatters.dateFormatter.string(from: window.end)
        var income = 0.0
        var expenses = 0.0
        for tx in transactions where tx.date >= first && tx.date < end {
            switch moneyBucket(tx.type) {
            case .income:  income += resolveAmountStatic(tx, baseCurrency: baseCurrency)
            case .expense: expenses += resolveAmountStatic(tx, baseCurrency: baseCurrency)
            case .none:    break
            }
        }
        return (income, expenses)
    }

    /// Amount resolver for static helper methods (no `self` needed).
    /// Returns the base-currency amount, or `0` for an unconvertible cross-currency
    /// tx on a cold cache (see `resolveAmountToBase` — never blends mismatched units).
    static func resolveAmountStatic(_ tx: Transaction, baseCurrency: String) -> Double {
        resolveAmountToBase(tx, baseCurrency: baseCurrency).amount
    }

    /// Returns the amount in `baseCurrency` via `CurrencyConverter.convertSync`,
    /// or `0` for an unconvertible cross-currency tx on a cold cache.
    nonisolated func resolveAmount(_ transaction: Transaction, baseCurrency: String) -> Double {
        Self.resolveAmountToBase(transaction, baseCurrency: baseCurrency).amount
    }

    /// Inline helper to avoid Calendar extension conflicts with Date+Helpers.swift.
    nonisolated func startOfMonth(_ calendar: Calendar, for date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    /// Calculates income/expenses for a specific transaction slice directly.
    ///
    /// Each monthly slice is independent, so this does the arithmetic per-slice with
    /// no shared cache. (Historically this existed to bypass a global single-slot
    /// summary cache that returned month[0]'s totals for every month; that cache has
    /// since been removed — cache audit #14 — but per-slice calculation remains the
    /// correct, allocation-light approach here.)
    private nonisolated func calculateMonthlySummary(
        transactions: [Transaction],
        baseCurrency: String,
        txDateMap: [String: Date]? = nil
    ) -> (income: Double, expenses: Double) {
        let today = Calendar.current.startOfDay(for: Date())
        // txDateMap fast path preferred; fallback allocates locally
        var income: Double = 0
        var expenses: Double = 0

        for tx in transactions {
            // Pre-parsed map when the caller supplied one, else parse directly. The old
            // code hoisted an optional DateFormatter out of the loop to amortise its cost;
            // FastDateParser is stateless and ~53× cheaper, so the fallback needs no
            // hoisting and no optional dance.
            guard let date = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date),
                  date <= today else { continue }
            let amount = resolveAmount(tx, baseCurrency: baseCurrency)
            switch Self.moneyBucket(tx.type) {
            case .income:  income += amount
            case .expense: expenses += amount
            case .none:    break
            }
        }
        return (income, expenses)
    }

    /// Converts a recurring series amount to monthly equivalent in baseCurrency.
    /// Pass `cache` (typically `preAggregated.seriesMonthlyEquivalents`) to skip the
    /// CurrencyConverter.convertSync call — pre-computed once during PreAggregatedData.build.
    nonisolated func seriesMonthlyEquivalent(
        _ series: RecurringSeries,
        baseCurrency: String,
        cache: [String: Double]? = nil
    ) -> Double {
        if let cached = cache?[series.id] { return cached }
        return Self.computeSeriesMonthlyEquivalent(series, baseCurrency: baseCurrency)
    }

    /// Static equivalent of `seriesMonthlyEquivalent` so it can be reused both as the
    /// instance method (legacy callers) and as the seed for `PreAggregatedData`'s
    /// pre-computed cache. Pure function — no `self` access — safe from any thread.
    nonisolated static func computeSeriesMonthlyEquivalent(_ series: RecurringSeries, baseCurrency: String) -> Double {
        let rawMonthly = monthlyAmount(of: series)
        if series.currency != baseCurrency,
           let converted = CurrencyConverter.convertSync(amount: rawMonthly, from: series.currency, to: baseCurrency) {
            return converted
        }
        return rawMonthly
    }

    /// A series' amount in a month, in the series' own currency.
    nonisolated static func monthlyAmount(of series: RecurringSeries) -> Double {
        let amount = NSDecimalNumber(decimal: series.amount).doubleValue
        switch series.frequency {
        case .daily:     return amount * 30
        case .weekly:    return amount * 4.33
        case .monthly:   return amount
        case .quarterly: return amount / 3
        case .yearly:    return amount / 12
        }
    }
}
