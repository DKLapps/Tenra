//
//  InsightsService+Spending.swift
//  Tenra
//
//  Top spending category, top merchant, period-over-period spending change,
//  average daily spending, spending spike detection, category trend, a merchant's
//  growing average check, spending by day of the week.
//

import Foundation
import os
import SwiftUI

extension InsightsService {

    // MARK: - MoM Reference Date Helper

    /// Returns the reference date for month-over-month comparisons.
    /// For current/rolling filters (e.g. "This Month", "Last 30 Days") this is today,
    /// so "this month" = the current calendar month.
    /// For historical filters (e.g. "Last Year", "Last 3 Months") this is the filter's
    /// INCLUSIVE last day (end - 1 second), because `timeFilter.dateRange().end` is
    /// EXCLUSIVE (e.g. "Last Month" Jan 2026 → end = Feb 1 2026 00:00:00).
    nonisolated func momReferenceDate(for timeFilter: TimeFilter) -> Date {
        let end = timeFilter.dateRange().end
        if Calendar.current.isDateInToday(end) || end > Date() {
            return Date()
        }
        return Calendar.current.date(byAdding: .second, value: -1, to: end) ?? end
    }

    // MARK: - Spending Insights

    nonisolated func generateSpendingInsights(
        filtered: [Transaction],
        allTransactions: [Transaction],
        periodSummary: PeriodSummary,
        timeFilter: TimeFilter,
        baseCurrency: String,
        cacheManager: TransactionCacheManager,
        currencyService: TransactionCurrencyService,
        granularity: InsightGranularity? = nil,
        periodPoints: [PeriodDataPoint] = [],
        txDateMap: [String: Date]? = nil,
        preAggregated: PreAggregatedData? = nil,
        categories: [CustomCategory]
    ) -> [Insight] {
        var insights: [Insight] = []
        // Loan payments count as expense here (canonical summaryContribution rule),
        // so this can't use filterService.filterByType(_:type:) — that matches the
        // raw `.expense` type only.
        let expenses = filtered.filter { InsightsService.moneyBucket($0.type) == .expense }
        guard !expenses.isEmpty else {
            Self.logger.debug("🛒 [Insights] Spending — SKIPPED (no expenses in period)")
            return insights
        }

        // 1. Top spending category
        // Narrow to the current granularity bucket when available so the breakdown
        // reflects only the current week / month / quarter / year — not the full window.
        let currentBucketPoint = granularity.flatMap { gran in
            periodPoints.first(where: { $0.key == gran.currentPeriodKey })
        }

        // Realized-only filter: the breakdown must exclude future-dated (unrealized)
        // transactions, matching the period totals (cp.expenses) which already apply
        // LedgerPolicyRule.isRealized. Without this, a future-dated expense in the
        // current bucket inflated the top-spending breakdown vs. its own % total.
        let isRealizedTx: (Transaction) -> Bool = { tx in
            let d = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date)
            return LedgerPolicyRule.isRealized(d)
        }

        // Index categories by name once — O(M) build + O(1) lookup per breakdown item.
        var categoryByName: [String: CustomCategory] = [:]
        categoryByName.reserveCapacity(categories.count)
        for cat in categories { categoryByName[cat.name] = cat }

        // Builds a sorted (desc) per-category breakdown for a set of expense txns.
        // `periodTotal` drives the percentage so it stays consistent with the period's
        // realized expense total (cp.expenses).
        let makeBreakdown: ([Transaction], Double) -> [CategoryBreakdownItem] = { txns, periodTotal in
            let groups = Dictionary(grouping: txns, by: { InsightsService.categoryKey(for: $0) })
            return groups
                .map { key, catTxns -> (key: String, total: Double, txns: [Transaction]) in
                    let total = catTxns.reduce(0.0) { $0 + self.resolveAmount($1, baseCurrency: baseCurrency) }
                    return (key: key, total: total, txns: catTxns)
                }
                .filter { !$0.key.isEmpty }
                .sorted { $0.total > $1.total }
                .map { item in
                    let cat = categoryByName[item.key]
                    // Synthetic categories (loan payments) have no CustomCategory —
                    // fall back to the baked-in system style so they still get an icon.
                    let synthetic = InsightsService.syntheticCategoryStyle(for: item.key)
                    let catColor = cat.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent
                    let subcategoryTotals = Dictionary(grouping: item.txns, by: { $0.subcategory ?? "" })
                        .compactMap { subKey, subTxns -> SubcategoryBreakdownItem? in
                            guard !subKey.isEmpty else { return nil }
                            let subTotal = subTxns.reduce(0.0) { $0 + self.resolveAmount($1, baseCurrency: baseCurrency) }
                            return SubcategoryBreakdownItem(
                                id: subKey, name: subKey, amount: subTotal,
                                percentage: item.total > 0 ? (subTotal / item.total) * 100 : 0
                            )
                        }
                        .sorted { $0.amount > $1.amount }
                    return CategoryBreakdownItem(
                        id: item.key,
                        categoryName: item.key,
                        amount: item.total,
                        percentage: periodTotal > 0 ? (item.total / periodTotal) * 100 : 0,
                        color: catColor,
                        iconSource: cat?.iconSource ?? synthetic?.icon,
                        subcategories: subcategoryTotals
                    )
                }
        }

        // Paged path: for a finite granularity, build one breakdown per period so the
        // detail view can swipe across periods (current → back to the first tx). The
        // card stays present even when the current period has no expenses (empty state).
        if let gran = granularity, gran != .allTime, !periodPoints.isEmpty {
            // Bucket realized expenses by period key in a single pass.
            var expensesByKey: [String: [Transaction]] = [:]
            let keyCalendar = AppCalendar.current
            for tx in expenses {
                guard let d = (txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date)),
                      LedgerPolicyRule.isRealized(d) else { continue }
                expensesByKey[gran.groupingKey(for: d, calendar: keyCalendar), default: []].append(tx)
            }

            let pages: [PeriodCategoryBreakdown] = periodPoints.map { pt in
                PeriodCategoryBreakdown(
                    id: pt.key,
                    label: gran.headingLabel(for: pt.key),
                    total: pt.expenses,
                    items: makeBreakdown(expensesByKey[pt.key] ?? [], pt.expenses)
                )
            }

            let currentKey = gran.currentPeriodKey
            let currentIdx = periodPoints.firstIndex(where: { $0.key == currentKey }) ?? (periodPoints.count - 1)
            let currentPage = pages.indices.contains(currentIdx) ? pages[currentIdx] : pages.last
            let topItem = currentPage?.items.first

            let metric: InsightMetric
            let subtitle: String
            let trend: InsightTrend?
            let severity: InsightSeverity
            if let top = topItem {
                let pct = (currentPage?.total ?? 0) > 0 ? (top.amount / currentPage!.total) * 100 : 0
                metric = InsightMetric(
                    value: top.amount,
                    formattedValue: Formatting.formatCurrencySmart(top.amount, currency: baseCurrency),
                    currency: baseCurrency, unit: nil
                )
                // The share goes in the subtitle ("Groceries, 34% of spending"), as DesignKit's
                // MetricCard means it: as a trend badge it read "↘ +34%", a change it is not.
                subtitle = Self.shareOfSpendingSubtitle(name: Self.categoryLabel(for: top.categoryName), sharePercent: pct)
                trend = nil
                // A share is no fault: rent over half of the month's spending, or a newcomer's
                // only record, is not "Needs attention".
                severity = .neutral
            } else {
                // Current period has no realized expenses — keep the card, show empty hero.
                metric = InsightMetric(
                    value: 0,
                    formattedValue: String(localized: "insights.noExpenses"),
                    currency: baseCurrency, unit: nil
                )
                subtitle = currentPage?.label ?? gran.headingLabel(for: currentKey)
                trend = nil
                severity = .neutral
            }

            Self.logger.debug("🛒 [Insights] Spending (paged) — periods=\(pages.count), currentIdx=\(currentIdx), currentTop='\(topItem?.categoryName ?? "—", privacy: .public)'")
            insights.append(Insight(
                id: "top_spending",
                type: .topSpendingCategory,
                title: String(localized: "insights.topCategory"),
                subtitle: subtitle,
                metric: metric,
                trend: trend,
                severity: severity,
                category: .spending,
                detailData: .categoryBreakdownPaged(CategoryBreakdownPages(periods: pages, currentIndex: currentIdx))
            ))
        } else {
            // Fallback / all-time path: a single non-paged breakdown for the current
            // bucket (or the whole window for .allTime).
            let topExpenses: [Transaction]
            let topTotalExpenses: Double

            if let cp = currentBucketPoint {
            _ = (cp.periodStart, cp.periodEnd) // topRange was unused
            // Use dateMap for O(1) date lookups — avoids O(N) DateFormatter re-parsing
            if let map = txDateMap {
                topExpenses = expenses.filter { tx in
                    guard let d = map[tx.date], d >= cp.periodStart, d < cp.periodEnd,
                          LedgerPolicyRule.isRealized(d) else { return false }
                    return true
                }
            } else {
                topExpenses = filterService.filterByTimeRange(expenses, start: cp.periodStart, end: cp.periodEnd)
                    .filter(isRealizedTx)
            }
            topTotalExpenses = cp.expenses
        } else if let gran = granularity, gran != .allTime {
            // No precomputed period point, but a finite granularity is selected — scope to
            // the current bucket's date range directly. Without this the top-category card
            // fell back to the full window below and showed all-time figures under e.g. month.
            let key = gran.currentPeriodKey
            let start = gran.periodStart(for: key)
            let end = gran.periodEnd(for: key)
            if let map = txDateMap {
                topExpenses = expenses.filter { tx in
                    guard let d = map[tx.date], d >= start, d < end,
                          LedgerPolicyRule.isRealized(d) else { return false }
                    return true
                }
            } else {
                topExpenses = filterService.filterByTimeRange(expenses, start: start, end: end)
                    .filter(isRealizedTx)
            }
            topTotalExpenses = topExpenses.reduce(0.0) { $0 + resolveAmount($1, baseCurrency: baseCurrency) }
        } else {
            _ = timeFilter.dateRange() // topRange was unused
            topExpenses = expenses.filter(isRealizedTx)
            topTotalExpenses = periodSummary.totalExpenses
        }

        // For .allTime with PreAggregatedData, use O(1) categoryTotals lookup.
        // For other granularities (or when preAggregated is nil), use the existing O(N) grouping.
        let sortedCategories: [(key: String, total: Double)]
        let categoryGroups: [String: [Transaction]]

        if granularity == .allTime, let catTotals = preAggregated?.categoryTotals, !catTotals.isEmpty {
            // O(1) path: dictionary already built in PreAggregatedData.build() single O(N) pass
            sortedCategories = catTotals
                .filter { !$0.key.isEmpty }
                .map { (key: $0.key, total: $0.value) }
                .sorted { $0.total > $1.total }
            // categoryGroups needed only for subcategory breakdown — build lazily only if needed
            categoryGroups = Dictionary(grouping: topExpenses, by: { InsightsService.categoryKey(for: $0) })
        } else {
            // Original O(N) path for non-allTime granularities
            categoryGroups = Dictionary(grouping: topExpenses, by: { InsightsService.categoryKey(for: $0) })
            sortedCategories = categoryGroups
                .map { key, txns in
                    let total = txns.reduce(0.0) { $0 + resolveAmount($1, baseCurrency: baseCurrency) }
                    return (key: key, total: total)
                }
                .sorted { $0.total > $1.total }
        }

        let topCategoryName = sortedCategories.first?.key ?? "—"
        let topCategoryAmount = sortedCategories.first?.total ?? 0
        Self.logger.debug("🛒 [Insights] Spending — bucket_expenses=\(topExpenses.count), categories=\(sortedCategories.count), top='\(topCategoryName, privacy: .public)' (\(String(format: "%.0f", topCategoryAmount), privacy: .public) \(baseCurrency, privacy: .public))")
        for cat in sortedCategories.prefix(5) {
            let pct = topTotalExpenses > 0 ? (cat.total / topTotalExpenses) * 100 : 0
            Self.logger.debug("   🛒 \(cat.key, privacy: .public): \(String(format: "%.0f", cat.total), privacy: .public) (\(String(format: "%.1f%%", pct), privacy: .public))")
        }

        if let top = sortedCategories.first {
            let percentage = topTotalExpenses > 0
                ? (top.total / topTotalExpenses) * 100
                : 0

            // Show ALL categories in breakdown (categoryByName indexed above)
            let breakdownItems: [CategoryBreakdownItem] = sortedCategories.map { item in
                let pct = topTotalExpenses > 0 ? (item.total / topTotalExpenses) * 100 : 0
                let cat = categoryByName[item.key]
                let synthetic = InsightsService.syntheticCategoryStyle(for: item.key)
                let catColor = cat.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent
                let txns = categoryGroups[item.key] ?? []

                let subcategoryTotals = Dictionary(grouping: txns, by: { $0.subcategory ?? "" })
                    .compactMap { subKey, subTxns -> SubcategoryBreakdownItem? in
                        guard !subKey.isEmpty else { return nil }
                        let subTotal = subTxns.reduce(0.0) { $0 + resolveAmount($1, baseCurrency: baseCurrency) }
                        return SubcategoryBreakdownItem(
                            id: subKey,
                            name: subKey,
                            amount: subTotal,
                            percentage: item.total > 0 ? (subTotal / item.total) * 100 : 0
                        )
                    }
                    .sorted { $0.amount > $1.amount }

                return CategoryBreakdownItem(
                    id: item.key,
                    categoryName: item.key,
                    amount: item.total,
                    percentage: pct,
                    color: catColor,
                    iconSource: cat?.iconSource ?? synthetic?.icon,
                    subcategories: subcategoryTotals
                )
            }

            insights.append(Insight(
                id: "top_spending_\(top.key)",
                type: .topSpendingCategory,
                title: String(localized: "insights.topCategory"),
                subtitle: Self.shareOfSpendingSubtitle(name: Self.categoryLabel(for: top.key), sharePercent: percentage),
                metric: InsightMetric(
                    value: top.total,
                    formattedValue: Formatting.formatCurrencySmart(top.total, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .neutral,
                category: .spending,
                detailData: .categoryBreakdown(breakdownItems)
            ))
            }
        }

        // 2. Period-over-period spending change.
        // Use granularity bucket lookup when periodPoints available; fall back to legacy scan.
        // Skip for .allTime — there is no meaningful "previous all-time period".
        if let gran = granularity, !periodPoints.isEmpty, gran != .allTime {
            let currentPoint = periodPoints.first(where: { $0.key == gran.currentPeriodKey })
            let prevPoint    = periodPoints.first(where: { $0.key == gran.previousPeriodKey })
            let thisTotal    = currentPoint?.expenses ?? 0
            // Up to the same day of the previous period, not all of it (previousPeriodToDate).
            let prevTotal    = Self.previousTotalsToDate(gran, transactions: allTransactions, baseCurrency: baseCurrency).expenses
            let comparison   = gran.comparisonToDateName()

            Self.logger.debug("🔄 [Insights] MoP spending (granularity) — this=\(String(format: "%.0f", thisTotal), privacy: .public), prev=\(String(format: "%.0f", prevTotal), privacy: .public)")

            if prevPoint != nil, prevTotal > 0 {
                let changePercent = ((thisTotal - prevTotal) / prevTotal) * 100
                let direction: TrendDirection = changePercent > 2 ? .up : (changePercent < -2 ? .down : .flat)
                let severity: InsightSeverity = changePercent > 20 ? .warning : (changePercent < -10 ? .positive : .neutral)

                insights.append(Insight(
                    id: "mom_spending",
                    type: .monthOverMonthChange,
                    title: gran.monthOverMonthTitle,
                    subtitle: comparison,
                    metric: InsightMetric(
                        value: thisTotal,
                        formattedValue: Formatting.formatCurrencySmart(thisTotal, currency: baseCurrency),
                        currency: baseCurrency,
                        unit: nil
                    ),
                    trend: InsightTrend(
                        direction: direction,
                        changePercent: changePercent,
                        changeAbsolute: thisTotal - prevTotal,
                        comparisonPeriod: comparison
                    ),
                    severity: severity,
                    category: .spending,
                    // Show the full granularity history (all periods), not just prev→current.
                    detailData: .periodTrend(periodPoints),
                    // The card's message is a pairwise comparison — bar pair, not a sparkline.
                    cardVisual: .barPair(
                        previous: prevTotal,
                        current: thisTotal,
                        color: direction == .up ? AppColors.Status.negative
                             : direction == .down ? AppColors.Status.positive
                             : AppColors.accent,
                        isProjection: false
                    )
                ))
            }
        } else if granularity == nil {
            // Legacy path: calendar-month O(N) scan (used when called from old timeFilter API).
            let calendar = Calendar.current
            let refDate = momReferenceDate(for: timeFilter)
            let thisMonthStart = startOfMonth(calendar, for: refDate)
            let fullMonthEnd = calendar.date(byAdding: .month, value: 1, to: thisMonthStart) ?? refDate
            let refDatePlusOneDay = calendar.date(byAdding: .day, value: 1, to: refDate) ?? fullMonthEnd
            let thisMonthEnd = min(fullMonthEnd, refDatePlusOneDay)

            if let prevMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonthStart),
               let prevMonthEnd = calendar.date(byAdding: .month, value: 1, to: prevMonthStart) {
                var thisMonthTotal: Double = 0
                var prevMonthTotal: Double = 0
                // Use txDateMap fast path when available — eliminates DateFormatter parse
                // (~16μs/tx × 19k = ~300ms saved per legacy MoM call).
                if let map = txDateMap {
                    for tx in allTransactions where Self.moneyBucket(tx.type) == .expense {
                        guard let txDate = map[tx.date] else { continue }
                        let amount = resolveAmount(tx, baseCurrency: baseCurrency)
                        if txDate >= thisMonthStart && txDate < thisMonthEnd { thisMonthTotal += amount }
                        else if txDate >= prevMonthStart && txDate < prevMonthEnd { prevMonthTotal += amount }
                    }
                } else {
                    for tx in allTransactions where Self.moneyBucket(tx.type) == .expense {
                        guard let txDate = FastDateParser.date(from: tx.date) else { continue }
                        let amount = resolveAmount(tx, baseCurrency: baseCurrency)
                        if txDate >= thisMonthStart && txDate < thisMonthEnd { thisMonthTotal += amount }
                        else if txDate >= prevMonthStart && txDate < prevMonthEnd { prevMonthTotal += amount }
                    }
                }
                if prevMonthTotal > 0 {
                    let changePercent = ((thisMonthTotal - prevMonthTotal) / prevMonthTotal) * 100
                    let direction: TrendDirection = changePercent > 2 ? .up : (changePercent < -2 ? .down : .flat)
                    let severity: InsightSeverity = changePercent > 20 ? .warning : (changePercent < -10 ? .positive : .neutral)
                    insights.append(Insight(
                        id: "mom_spending",
                        type: .monthOverMonthChange,
                        title: String(localized: "insights.monthOverMonth"),
                        subtitle: String(localized: "insights.vsPreviousPeriod"),
                        metric: InsightMetric(
                            value: thisMonthTotal,
                            formattedValue: Formatting.formatCurrencySmart(thisMonthTotal, currency: baseCurrency),
                            currency: baseCurrency, unit: nil
                        ),
                        trend: InsightTrend(
                            direction: direction, changePercent: changePercent,
                            changeAbsolute: thisMonthTotal - prevMonthTotal,
                            comparisonPeriod: String(localized: "insights.vsPreviousPeriod")
                        ),
                        severity: severity, category: .spending, detailData: nil,
                        cardVisual: .barPair(
                            previous: prevMonthTotal,
                            current: thisMonthTotal,
                            color: direction == .up ? AppColors.Status.negative
                                 : direction == .down ? AppColors.Status.positive
                                 : AppColors.accent,
                            isProjection: false
                        )
                    ))
                }
            }
        }

        // 3. Average daily spending.
        // Compute from current/previous granularity bucket when available.
        if let gran = granularity, !periodPoints.isEmpty {
            let currentPoint = periodPoints.first(where: { $0.key == gran.currentPeriodKey })
            let now = Date()
            let currentDays = currentPoint.map { Self.daysForDailyAverage(periodStart: $0.periodStart, periodEnd: $0.periodEnd, now: now) } ?? 1
            let currentAvgDaily = (currentPoint?.expenses ?? 0) / Double(currentDays)
            // Against the same days of the previous period: rent on the 1st spread over the first
            // three days of a month and over all of the last one read as "+500%".
            let before = gran.previousPeriodToDate(now: now)
            let prevDays = before.map { Self.daysForDailyAverage(periodStart: $0.start, periodEnd: $0.end, now: now) } ?? 1
            let prevAvgDaily = before == nil
                ? 0
                : Self.previousTotalsToDate(gran, transactions: allTransactions, baseCurrency: baseCurrency, now: now).expenses / Double(prevDays)
            let changePercent   = prevAvgDaily > 0 ? ((currentAvgDaily - prevAvgDaily) / prevAvgDaily) * 100 : 0.0
            let direction: TrendDirection = changePercent > 2 ? .up : (changePercent < -2 ? .down : .flat)

            Self.logger.debug("📆 [Insights] Avg daily (granularity) — current=\(String(format: "%.0f", currentAvgDaily), privacy: .public), prev=\(String(format: "%.0f", prevAvgDaily), privacy: .public), change=\(String(format: "%+.1f%%", changePercent), privacy: .public)")

            insights.append(Insight(
                id: "avg_daily",
                type: .averageDailySpending,
                title: String(localized: "insights.avgDailySpending"),
                subtitle: currentPoint?.label ?? "",
                metric: InsightMetric(
                    value: currentAvgDaily,
                    formattedValue: Formatting.formatCurrencySmart(currentAvgDaily, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: prevAvgDaily > 0 ? InsightTrend(
                    direction: direction,
                    changePercent: changePercent,
                    changeAbsolute: currentAvgDaily - prevAvgDaily,
                    comparisonPeriod: gran.comparisonToDateName(now: now)
                ) : nil,
                severity: .neutral,
                category: .spending,
                // Show the full granularity history (all periods), not just prev→current.
                detailData: .periodTrend(periodPoints)
            ))
        } else {
            let calendar = Calendar.current
            let refDate = momReferenceDate(for: timeFilter)
            let periodRange = timeFilter.dateRange()
            let days = max(1, calendar.dateComponents([.day], from: periodRange.start, to: min(periodRange.end, refDate)).day ?? 1)
            let avgDaily = periodSummary.totalExpenses / Double(days)

            Self.logger.debug("📆 [Insights] Avg daily — totalExpenses=\(String(format: "%.0f", periodSummary.totalExpenses), privacy: .public), days=\(days), avg=\(String(format: "%.0f", avgDaily), privacy: .public) \(baseCurrency, privacy: .public)")

            insights.append(Insight(
                id: "avg_daily",
                type: .averageDailySpending,
                title: String(localized: "insights.avgDailySpending"),
                subtitle: "\(days) " + String(localized: "insights.days"),
                metric: InsightMetric(
                    value: avgDaily,
                    formattedValue: Formatting.formatCurrencySmart(avgDaily, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .neutral,
                category: .spending,
                detailData: nil
            ))
        }

        return insights
    }

    // MARK: - Top merchant

    /// Merchants the detail lists, largest first.
    nonisolated static let topMerchantListLimit = 10
    /// A bucket with fewer merchants tells nothing the person does not know.
    nonisolated static let topMerchantMinimumMerchants = 3

    /// "Groceries, 34% of spending": the name of a top card (category or merchant) and its share,
    /// in the reader's percent format.
    nonisolated static func shareOfSpendingSubtitle(name: String, sharePercent: Double) -> String {
        let share = NumberDisplay.percent(sharePercent)
        return String(format: String(localized: "insights.topCategory.share"), name, share)
    }

    /// The days a bucket's daily average divides by: all of them once it is over, the days so
    /// far (today included) while it is under way. Dividing the month under way by all its days
    /// made 3 500 ₸ on the 5th read as 117 ₸ a day, and every early-month trend look like a fall.
    nonisolated static func daysForDailyAverage(
        periodStart: Date,
        periodEnd: Date,
        now: Date,
        calendar: Calendar = .current
    ) -> Int {
        let end: Date
        if now >= periodEnd {
            end = periodEnd
        } else {
            end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? periodEnd
        }
        return max(1, calendar.dateComponents([.day], from: periodStart, to: min(end, periodEnd)).day ?? 1)
    }

    /// Where the money of the current bucket went, by merchant (docs/plan-auto-capture.md §7):
    /// realized `.expense` transactions grouped by `CategorySuggestionService.normalizedMerchant`,
    /// so "MAGNUM 12" and "MAGNUM 45" are one merchant. A description that only repeats its
    /// category's name ("Groceries" in Groceries) names no merchant and is left out. Loan
    /// payments name no shop either, but count in the total the share is of, as the top
    /// category's does (the bucket's realized expenses). The detail lists the top 10, each
    /// in the colour and icon of the category used most there. Points merged into a brand
    /// count as the brand, under its name, and an operation linked to a merchant by hand as
    /// that merchant's (`brands`, MerchantGroupStore).
    nonisolated func generateTopMerchant(
        transactions: [Transaction],
        granularity: InsightGranularity,
        periodPoints: [PeriodDataPoint],
        txDateMap: [String: Date]?,
        baseCurrency: String,
        categories: [CustomCategory],
        brands: MerchantBrands = .none
    ) -> Insight? {
        let currentKey = granularity.currentPeriodKey
        let range: (start: Date, end: Date)? = granularity == .allTime
            ? nil
            : (granularity.periodStart(for: currentKey), granularity.periodEnd(for: currentKey))

        struct MerchantTotal {
            var total = 0.0
            var latestDate = ""
            var latestDescription = ""
            var totalByCategory: [String: Double] = [:]
        }
        var merchants: [String: MerchantTotal] = [:]
        // Descriptions repeat: each is normalized once.
        var keyByDescription: [String: String] = [:]
        var bucketTotal = 0.0
        for tx in transactions where InsightsService.moneyBucket(tx.type) == .expense {
            guard let date = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date),
                  LedgerPolicyRule.isRealized(date) else { continue }
            if let range, date < range.start || date >= range.end { continue }
            let amount = resolveAmount(tx, baseCurrency: baseCurrency)
            bucketTotal += amount
            guard tx.type == .expense else { continue }

            let described: String
            if let cached = keyByDescription[tx.description] {
                described = cached
            } else {
                described = CategorySuggestionService.normalizedMerchant(tx.description)
                keyByDescription[tx.description] = described
            }
            let key = brands.isEmpty ? described : brands.merchant(of: tx, described: described)
            guard key.count >= CategorySuggestionService.minimumMerchantLength,
                  key != CategorySuggestionService.normalizedMerchant(tx.category) else { continue }

            var merchant = merchants[key, default: MerchantTotal()]
            merchant.total += amount
            if tx.date >= merchant.latestDate {
                merchant.latestDate = tx.date
                merchant.latestDescription = tx.description
            }
            merchant.totalByCategory[InsightsService.categoryKey(for: tx), default: 0] += amount
            merchants[key] = merchant
        }

        let ranked = merchants
            .filter { $0.value.total > 0 }
            .sorted { $0.value.total != $1.value.total ? $0.value.total > $1.value.total : $0.key < $1.key }
        guard ranked.count >= Self.topMerchantMinimumMerchants else { return nil }

        var periodTotal = bucketTotal
        if range != nil, let point = periodPoints.first(where: { $0.key == currentKey }) {
            periodTotal = point.expenses
        }
        var categoryByName: [String: CustomCategory] = [:]
        for category in categories { categoryByName[category.name] = category }

        let items: [CategoryBreakdownItem] = ranked.prefix(Self.topMerchantListLimit).map { entry in
            let usual = entry.value.totalByCategory
                .max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?
                .key ?? ""
            let category = categoryByName[usual]
            let synthetic = InsightsService.syntheticCategoryStyle(for: usual)
            return CategoryBreakdownItem(
                id: entry.key,
                categoryName: brands.brandName(entry.key) ?? MerchantName.displayName(entry.value.latestDescription),
                amount: entry.value.total,
                percentage: periodTotal > 0 ? (entry.value.total / periodTotal) * 100 : 0,
                color: category.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent,
                iconSource: category?.iconSource ?? synthetic?.icon,
                subcategories: []
            )
        }
        guard let top = items.first else { return nil }

        return Insight(
            id: "top_merchant",
            type: .topMerchant,
            title: String(localized: "insights.topMerchant"),
            // The share in words, like the top category: as a trend badge it read "↘ +22%".
            subtitle: Self.shareOfSpendingSubtitle(name: top.categoryName, sharePercent: top.percentage),
            metric: InsightMetric(
                value: top.amount,
                formattedValue: Formatting.formatCurrencySmart(top.amount, currency: baseCurrency),
                currency: baseCurrency, unit: nil
            ),
            trend: nil,
            severity: .neutral,
            category: .spending,
            detailData: .categoryBreakdown(items)
        )
    }

    // MARK: - Spending Spike

    /// The category that took far more than usual by this day of the month (`categoriesAboveUsual`):
    /// the push, Ten's message and the card on Analytics name the same figure.
    nonisolated func generateSpendingSpike(
        baseCurrency: String,
        transactions: [Transaction],
        preAggregated: PreAggregatedData? = nil,
        now: Date = Date()
    ) -> Insight? {
        guard let rise = Self.categoriesAboveUsual(
            transactions: transactions, baseCurrency: baseCurrency, rates: RateSnapshot(),
            firstRecord: preAggregated?.firstDate ?? Self.firstRecordDate(in: transactions), now: now
        ).first else { return nil }
        let multiplier = rise.usual > 0 ? rise.spent / rise.usual : 0

        Self.logger.debug("⚡️ [Insights] SpendingSpike — '\(rise.key, privacy: .public)' ×\(String(format: "%.1f", multiplier), privacy: .public)")
        return Insight(
            id: "spending_spike",
            type: .spendingSpike,
            title: String(localized: "insights.spendingSpike"),
            subtitle: Self.categoryLabel(for: rise.key),
            metric: InsightMetric(
                value: rise.spent,
                formattedValue: Formatting.formatCurrencySmart(rise.spent, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: InsightTrend(
                direction: .up,
                changePercent: (multiplier - 1) * 100,
                changeAbsolute: rise.spent - rise.usual,
                comparisonPeriod: String(localized: "insights.vsAverage")
            ),
            severity: multiplier > 2 ? .critical : .warning,
            category: .spending,
            detailData: nil,
            // Gauge vs the category's own usual spending by this day (norm tick).
            cardVisual: .halfGauge(
                value: rise.spent,
                norm: rise.usual,
                color: multiplier > 2 ? AppColors.Status.negative : AppColors.Status.warning
            ),
            subject: InsightSubject(key: rise.key, before: rise.lastMonth)
        )
    }

    /// A category that took more than usual by this day of the month.
    struct CategoryRise: Equatable, Sendable {
        let key: String
        /// This month up to today.
        let spent: Double
        /// Last month up to the same day.
        let lastMonth: Double
        /// The average of the last three months up to the same day.
        let usual: Double
    }

    nonisolated static let riseMultiplier = 1.5
    /// A rise smaller than this share of what a month usually takes by this day is noise.
    nonisolated static let riseMinimumShare = 0.03

    /// The categories whose everyday spending by today is at least `riseMultiplier` of the last
    /// three months' by the same day, and over last month's too; largest rise first. Series, loan
    /// payments and one payment larger than the rest of its category together (rent by hand, a sofa)
    /// raise no alarm by coming on another day. Empty until three full months are recorded.
    nonisolated static func categoriesAboveUsual(
        transactions: [Transaction],
        baseCurrency: String,
        rates: RateSnapshot,
        firstRecord: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [CategoryRise] {
        guard let month = calendar.dateInterval(of: .month, for: now),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let firstRecord else { return [] }
        let day = calendar.component(.day, from: now)
        let isLastDay = tomorrow >= month.end
        // This month's window, then the three before it, newest first; ends exclusive.
        var windows: [(first: String, end: String)] = [
            (FastDateParser.string(from: month.start), FastDateParser.string(from: tomorrow)),
        ]
        var earliest = month.start
        for back in 1...3 {
            guard let start = calendar.date(byAdding: .month, value: -back, to: month.start),
                  let wholeEnd = calendar.date(byAdding: .month, value: 1, to: start),
                  let sameDay = calendar.date(byAdding: .day, value: day, to: start) else { return [] }
            windows.append((
                FastDateParser.string(from: start),
                FastDateParser.string(from: isLastDay ? wholeEnd : min(sameDay, wholeEnd))
            ))
            earliest = start
        }
        guard calendar.startOfDay(for: firstRecord) <= earliest else { return [] }

        // By category and window: everything, and the amounts that can raise an alarm.
        var total: [String: [Double]] = [:]
        var amounts: [String: [[Double]]] = [:]
        var usualTotal = 0.0
        for tx in transactions where moneyBucket(tx.type) == .expense {
            guard let window = windows.firstIndex(where: { tx.date >= $0.first && tx.date < $0.end }) else { continue }
            let amount = resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
            let key = categoryKey(for: tx)
            total[key, default: [0, 0, 0, 0]][window] += amount
            if window > 0 { usualTotal += amount / 3 }
            guard tx.recurringSeriesId == nil, !tx.isOneOff, tx.type == .expense else { continue }
            amounts[key, default: [[], [], [], []]][window].append(amount)
        }

        return amounts.compactMap { key, windows -> CategoryRise? in
            let everyday = windows.map(withoutLumps)
            let usual = (everyday[1] + everyday[2] + everyday[3]) / 3
            guard usual > 0, everyday[0] >= usual * riseMultiplier,
                  everyday[0] - usual >= usualTotal * riseMinimumShare,
                  let sums = total[key], sums[0] > sums[1] else { return nil }
            return CategoryRise(key: key, spent: sums[0], lastMonth: sums[1], usual: (sums[1] + sums[2] + sums[3]) / 3)
        }
        .filter { $0.spent > $0.usual }
        // The name breaks ties, so the card does not change between passes.
        .sorted { ($0.spent - $0.usual, $1.key) > ($1.spent - $1.usual, $0.key) }
    }

    /// The amounts' total without those larger than all the others together.
    private nonisolated static func withoutLumps(_ amounts: [Double]) -> Double {
        var rest = amounts.reduce(0, +)
        for amount in amounts.sorted(by: >) {
            guard amounts.count > 1, amount > rest - amount, rest > amount else { break }
            rest -= amount
        }
        return amounts.count > 1 ? rest : 0
    }

    // MARK: - Large Transaction (audit 2026-07)

    /// Copilot-style "big expense" detector: the largest non-recurring realized expense
    /// of the last 30 days, when it exceeds 4× the average expense transaction of the
    /// last 90 days. Recurring charges (rent, subscriptions) never fire it — the key
    /// predicate every benchmark app applies. Granularity-independent (shared).
    nonisolated func generateLargeTransaction(
        baseCurrency: String,
        transactions: [Transaction],
        txDateMap: [String: Date]? = nil
    ) -> Insight? {
        let calendar = Calendar.current
        let now = Date()
        guard let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: now),
              let ninetyDaysAgo = calendar.date(byAdding: .day, value: -90, to: now) else { return nil }

        // One pass: 90-day baseline (all realized expenses) + 30-day non-recurring candidate.
        var baselineTotal = 0.0
        var baselineCount = 0
        var candidate: (tx: Transaction, amountBase: Double, date: Date)?
        for tx in transactions where tx.type == .expense {
            guard let d = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date),
                  d >= ninetyDaysAgo, d <= now else { continue }
            let amountBase = resolveAmount(tx, baseCurrency: baseCurrency)
            baselineTotal += amountBase
            baselineCount += 1
            if d >= thirtyDaysAgo, tx.recurringSeriesId == nil, !tx.isOneOff,
               amountBase > (candidate?.amountBase ?? 0) {
                candidate = (tx, amountBase, d)
            }
        }

        // A thin baseline makes the multiplier meaningless — require real history.
        guard baselineCount >= 20, let candidate else { return nil }
        let avgTx = baselineTotal / Double(baselineCount)
        guard avgTx > 0 else { return nil }
        let multiplier = candidate.amountBase / avgTx
        guard multiplier >= 4 else { return nil }

        let severity: InsightSeverity = multiplier >= 8 ? .warning : .neutral
        let dateLabel = DateFormatters.day(candidate.date, includeYear: true, abbreviated: true)
        let name = candidate.tx.description.isEmpty ? candidate.tx.category : candidate.tx.description

        let model = InsightFormulaModel(
            id: "largeTransaction_\(candidate.tx.id)",
            titleKey: "insights.formula.largeTransaction.title",
            icon: "creditcard.trianglebadge.exclamationmark",
            color: severity.color,
            heroValueText: Formatting.formatCurrencySmart(candidate.amountBase, currency: baseCurrency),
            heroLabelKey: "insights.formula.largeTransaction.heroLabel",
            formulaHeaderKey: "insights.formula.largeTransaction.formulaHeader",
            formulaRows: [
                InsightFormulaRow(id: "name", labelKey: "insights.formula.largeTransaction.row.name", value: 0, kind: .rawText(name)),
                InsightFormulaRow(id: "date", labelKey: "insights.formula.largeTransaction.row.date", value: 0, kind: .rawText(dateLabel)),
                InsightFormulaRow(id: "category", labelKey: "insights.formula.largeTransaction.row.category", value: 0, kind: .rawText(candidate.tx.category)),
                InsightFormulaRow(id: "amount", labelKey: "insights.formula.largeTransaction.row.amount", value: candidate.amountBase, kind: .currency),
                InsightFormulaRow(id: "avgTx", labelKey: "insights.formula.largeTransaction.row.avgTx", value: avgTx, kind: .currency),
                InsightFormulaRow(id: "multiplier", labelKey: "insights.formula.largeTransaction.row.multiplier", value: multiplier, kind: .rawText(String(format: "×%.1f", multiplier)), isEmphasised: true)
            ],
            explainerKey: "insights.formula.largeTransaction.explainer",
            recommendation: String(localized: "insights.formula.largeTransaction.rec"),
            baseCurrency: baseCurrency
        )

        Self.logger.debug("💳 [Insights] LargeTransaction — '\(name, privacy: .public)' \(String(format: "%.0f", candidate.amountBase), privacy: .public) \(baseCurrency, privacy: .public) = ×\(String(format: "%.1f", multiplier), privacy: .public) avg")
        return Insight(
            id: "large_tx_\(candidate.tx.id)",
            type: .largeTransaction,
            title: String(localized: "insights.largeTransaction"),
            subtitle: String(format: String(localized: "insights.pairFormat"), name, dateLabel),
            metric: InsightMetric(
                value: candidate.amountBase,
                formattedValue: Formatting.formatCurrencySmart(candidate.amountBase, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: nil,
            severity: severity,
            category: .spending,
            detailData: .formulaBreakdown(model),
            // Gauge vs the 90-day average bill — the norm tick pinned near the
            // start of an almost-full arc IS the "×14 the usual" story.
            cardVisual: .halfGauge(
                value: candidate.amountBase,
                norm: avgTx,
                color: multiplier >= 8 ? AppColors.Status.negative : AppColors.Status.warning
            )
        )
    }

    // MARK: - Average check growth

    /// Visits a merchant needs in each window for its average check to mean something.
    nonisolated static let checkGrowthMinimumVisits = 3
    /// Below this the change is noise: one larger basket, a sale ending.
    nonisolated static let checkGrowthThreshold = 0.15
    nonisolated static let checkGrowthWindowDays = 90

    /// The merchant whose average check grew most (docs/plan-auto-capture.md §7): the last 90
    /// days against the 90 before, at least 3 visits in each, up at least 15 %. Realized
    /// one-off `.expense` transactions grouped by `normalizedMerchant`; a subscription's new
    /// price is `subscriptionPriceIncrease`'s. "Most" in money: (now − before) × visits now, so
    /// a coffee up 30 % ranks below groceries up 20 %. The same for every granularity (shared).
    nonisolated func generateAverageCheckGrowth(
        baseCurrency: String,
        transactions: [Transaction],
        txDateMap: [String: Date]? = nil,
        now: Date = Date()
    ) -> Insight? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let recentStart = calendar.date(byAdding: .day, value: -Self.checkGrowthWindowDays, to: today),
              let earlierStart = calendar.date(byAdding: .day, value: -Self.checkGrowthWindowDays, to: recentStart)
        else { return nil }

        struct CheckWindow {
            var total = 0.0
            var visits = 0
            var average: Double { visits > 0 ? total / Double(visits) : 0 }
        }
        struct MerchantChecks {
            var earlier = CheckWindow()
            var recent = CheckWindow()
            var latestDate = ""
            var latestDescription = ""
        }
        var merchants: [String: MerchantChecks] = [:]
        // Descriptions repeat: each is normalized once.
        var keyByDescription: [String: String] = [:]
        for tx in transactions where tx.type == .expense && tx.recurringSeriesId == nil && !tx.isOneOff {
            guard let date = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date),
                  date >= earlierStart, date <= today else { continue }
            let key: String
            if let cached = keyByDescription[tx.description] {
                key = cached
            } else {
                key = CategorySuggestionService.normalizedMerchant(tx.description)
                keyByDescription[tx.description] = key
            }
            guard key.count >= CategorySuggestionService.minimumMerchantLength else { continue }

            let amount = resolveAmount(tx, baseCurrency: baseCurrency)
            var merchant = merchants[key, default: MerchantChecks()]
            if date >= recentStart {
                merchant.recent.total += amount
                merchant.recent.visits += 1
            } else {
                merchant.earlier.total += amount
                merchant.earlier.visits += 1
            }
            if tx.date >= merchant.latestDate {
                merchant.latestDate = tx.date
                merchant.latestDescription = tx.description
            }
            merchants[key] = merchant
        }

        var best: (key: String, checks: MerchantChecks, extra: Double)?
        for (key, checks) in merchants {
            guard checks.earlier.visits >= Self.checkGrowthMinimumVisits,
                  checks.recent.visits >= Self.checkGrowthMinimumVisits,
                  checks.earlier.average > 0,
                  checks.recent.average >= checks.earlier.average * (1 + Self.checkGrowthThreshold)
            else { continue }
            let extra = (checks.recent.average - checks.earlier.average) * Double(checks.recent.visits)
            if let current = best, current.extra > extra || (current.extra == extra && current.key < key) { continue }
            best = (key, checks, extra)
        }
        guard let best else { return nil }

        let before = best.checks.earlier.average
        let after = best.checks.recent.average
        let growth = (after / before - 1) * 100
        let name = MerchantName.displayName(best.checks.latestDescription)

        let model = InsightFormulaModel(
            id: "checkGrowth_\(best.key)",
            titleKey: "insights.formula.checkGrowth.title",
            icon: "receipt",
            color: AppColors.Status.warning,
            heroValueText: Formatting.formatCurrencySmart(after, currency: baseCurrency),
            heroLabelKey: "insights.formula.checkGrowth.heroLabel",
            formulaHeaderKey: "insights.formula.checkGrowth.formulaHeader",
            formulaRows: [
                InsightFormulaRow(id: "merchant", labelKey: "insights.formula.checkGrowth.row.merchant", value: 0, kind: .rawText(name)),
                InsightFormulaRow(id: "before", labelKey: "insights.formula.checkGrowth.row.before", value: before, kind: .currency),
                InsightFormulaRow(id: "after", labelKey: "insights.formula.checkGrowth.row.after", value: after, kind: .currency),
                InsightFormulaRow(id: "visits", labelKey: "insights.formula.checkGrowth.row.visits", value: 0, kind: .rawText("\(best.checks.earlier.visits) → \(best.checks.recent.visits)")),
                InsightFormulaRow(id: "growth", labelKey: "insights.formula.checkGrowth.row.growth", value: growth, kind: .percent, isEmphasised: true)
            ],
            explainerKey: "insights.formula.checkGrowth.explainer",
            recommendation: String(localized: "insights.formula.checkGrowth.rec"),
            baseCurrency: baseCurrency
        )

        Self.logger.debug("🧾 [Insights] CheckGrowth — '\(name, privacy: .public)' \(String(format: "%.0f", before), privacy: .public) → \(String(format: "%.0f", after), privacy: .public)")
        return Insight(
            id: "check_growth",
            type: .averageCheckGrowth,
            title: String(localized: "insights.checkGrowth"),
            subtitle: name,
            metric: InsightMetric(
                value: after,
                formattedValue: Formatting.formatCurrencySmart(after, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: InsightTrend(
                direction: .up,
                changePercent: growth,
                changeAbsolute: after - before,
                comparisonPeriod: String(localized: "insights.checkGrowth.comparison")
            ),
            severity: .neutral,
            category: .spending,
            detailData: .formulaBreakdown(model),
            // Was / now: the average check of the 90 days before against the last 90.
            cardVisual: .barPair(previous: before, current: after, color: AppColors.Status.warning, isProjection: false),
            subject: InsightSubject(key: best.key, before: before)
        )
    }

    // MARK: - Category Trend

    /// Finds the expense category that has been rising for the most calendar months in a row (min 3
    /// rises). A month without spending in it ends the run, as does the month of the first record
    /// when it was not recorded whole. The month under way joins only once it is past the last one:
    /// before that it is unfinished, not a fall.
    nonisolated func generateCategoryTrend(baseCurrency: String, granularity: InsightGranularity, transactions: [Transaction], preAggregated: PreAggregatedData? = nil) -> Insight? {
        // Lookback window scales with granularity. Internal resolution stays monthly
        // (streak detection at month grain is the most useful signal); granularity
        // only changes how far back we look.
        let lookbackMonths: Int
        switch granularity {
        case .week:    lookbackMonths = 4 // three rises need four full months
        case .month:   lookbackMonths = 6
        case .quarter: lookbackMonths = 12
        case .year:    lookbackMonths = 24
        case .allTime: lookbackMonths = 12
        }

        let calendar = Calendar.current
        let now = Date()
        guard let lookbackStart = calendar.date(byAdding: .month, value: -lookbackMonths, to: startOfMonth(calendar, for: now)) else { return nil }

        // Use preAggregated O(M) lookup when available; fall back to O(N) scan
        let monthlyAggregates: [InMemoryCategoryMonthTotal]
        if let preAggregated {
            monthlyAggregates = preAggregated.categoryMonthTotalsInRange(from: lookbackStart, to: now)
        } else {
            monthlyAggregates = Self.computeCategoryMonthTotals(
                from: transactions, from: lookbackStart, to: now, baseCurrency: baseCurrency
            )
        }
        guard monthlyAggregates.count >= 4 else { return nil }

        let byCategory = Dictionary(grouping: monthlyAggregates, by: { $0.categoryName })

        var bestCategory: String? = nil
        var bestStreak = 1
        var bestLatestAmount: Double = 0
        var bestChangePercent: Double = 0
        var bestSorted: [InMemoryCategoryMonthTotal] = []

        let thisMonth = Self.monthIndex(of: now, calendar: calendar)
        // The first month recorded whole.
        let firstMonth = (preAggregated?.firstDate ?? Self.firstRecordDate(in: transactions)).map { first in
            Self.monthIndex(of: first, calendar: calendar) + (calendar.component(.day, from: first) == 1 ? 0 : 1)
        } ?? thisMonth
        for (catName, records) in byCategory {
            guard let run = Self.risingRun(records, thisMonth: thisMonth, firstMonth: firstMonth) else { continue }
            let streak = run.count - 1
            // The name breaks ties, so the card does not change between passes.
            if streak > bestStreak || (streak == bestStreak && catName < bestCategory ?? "") {
                bestStreak = streak
                bestCategory = catName
                bestLatestAmount = run[run.count - 1].totalExpenses
                let prevAmount = run[run.count - 2].totalExpenses
                bestChangePercent = prevAmount > 0 ? ((bestLatestAmount - prevAmount) / prevAmount) * 100 : 0
                bestSorted = run
            }
        }

        guard let category = bestCategory else { return nil }
        let catName = Self.categoryLabel(for: category)

        // Build per-month rows for the formula breakdown — last 6 records max so the
        // card stays scannable. Month name on the left (full + year), amount on the
        // right via the design-system currency formatter.
        let displayRecords = Array(bestSorted.suffix(6))
        var formulaRows: [InsightFormulaRow] = displayRecords.map { rec in
            var comps = DateComponents(); comps.year = rec.year; comps.month = rec.month; comps.day = 1
            let date = calendar.date(from: comps) ?? Date()
            let label = Self.monthYearFormatter.string(from: date)
            return InsightFormulaRow(
                id: "\(rec.year)-\(rec.month)",
                labelKey: "insights.formula.categoryTrend.row.month",
                labelText: label,
                value: rec.totalExpenses,
                kind: .currency
            )
        }
        formulaRows.append(InsightFormulaRow(
            id: "delta",
            labelKey: "insights.formula.categoryTrend.row.delta",
            value: bestChangePercent,
            kind: .percent,
            isEmphasised: true
        ))

        let recommendation = String(
            format: NSLocalizedString("insights.formula.categoryTrend.rec", comment: "Category, then a count with plural forms in Localizable.stringsdict"),
            catName, bestStreak + 1
        )

        let model = InsightFormulaModel(
            id: "categoryTrend",
            titleKey: "insights.formula.categoryTrend.title",
            icon: "chart.line.uptrend.xyaxis",
            color: AppColors.Status.warning,
            heroValueText: catName,
            heroLabelKey: "insights.formula.categoryTrend.heroLabel",
            formulaHeaderKey: "insights.formula.categoryTrend.formulaHeader",
            formulaRows: formulaRows,
            explainerKey: "insights.formula.categoryTrend.explainer",
            recommendation: recommendation,
            baseCurrency: baseCurrency
        )

        Self.logger.debug("📈 [Insights] CategoryTrend — '\(catName, privacy: .public)' rising \(bestStreak + 1) months, lookback=\(lookbackMonths)mo")
        return Insight(
            id: "category_trend_\(category)",
            type: .categoryTrend,
            title: String(localized: "insights.categoryTrend"),
            // "Cafe, rising for 4 months": without the name the card said what rises only inside.
            subtitle: String(
                format: String(localized: "insights.pairFormat"),
                catName,
                String(format: NSLocalizedString("insights.categoryTrend.risingMonths", comment: "Count with plural forms in Localizable.stringsdict"), bestStreak + 1)
            ),
            metric: InsightMetric(
                value: bestLatestAmount,
                formattedValue: Formatting.formatCurrencySmart(bestLatestAmount, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: InsightTrend(
                direction: .up,
                changePercent: bestChangePercent,
                changeAbsolute: nil,
                comparisonPeriod: String(localized: "insights.vsPreviousPeriod")
            ),
            severity: .warning,
            category: .spending,
            detailData: .formulaBreakdown(model),
            // The category's own rising curve — built from the same month records
            // the formula rows show (streak ≥ 3 guarantees ≥ 4 points).
            cardVisual: .sparkline(
                points: displayRecords.map { rec in
                    var comps = DateComponents()
                    comps.year = rec.year; comps.month = rec.month; comps.day = 1
                    let start = calendar.date(from: comps) ?? Date()
                    let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
                    let key = String(format: "%04d-%02d", rec.year, rec.month)
                    return PeriodDataPoint(
                        id: key, granularity: .month,
                        key: key,
                        // Real axis label — HeroSparkline plots these points on a
                        // category x-axis, where empty labels collapse into one
                        // duplicate category (MiniSparkline ignores labels).
                        periodStart: start, periodEnd: end,
                        label: InsightGranularity.month.periodLabel(for: key),
                        income: 0, expenses: rec.totalExpenses, cumulativeBalance: nil
                    )
                },
                series: .spending,
                projectedValue: nil,
                markExtremes: false
            ),
            // From the first month of the rise.
            subject: bestSorted.first.map { InsightSubject(key: category, before: $0.totalExpenses) }
        )
    }

    /// Months since year 0: neighbours differ by one.
    private nonisolated static func monthIndex(of date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
    }

    /// The months of a category's rise up to now, oldest first: each the next calendar month with
    /// more spent than the one before. It ends with the month under way when that is already past
    /// the last full one, else with the last full month. Nil with fewer than three rises.
    nonisolated static func risingRun(
        _ records: [InMemoryCategoryMonthTotal],
        thisMonth: Int,
        firstMonth: Int
    ) -> [InMemoryCategoryMonthTotal]? {
        var byMonth: [Int: InMemoryCategoryMonthTotal] = [:]
        for record in records { byMonth[record.year * 12 + record.month - 1] = record }
        func amount(_ month: Int) -> Double { byMonth[month]?.totalExpenses ?? 0 }

        var month = amount(thisMonth) > amount(thisMonth - 1) ? thisMonth : thisMonth - 1
        var run: [InMemoryCategoryMonthTotal] = []
        while month >= firstMonth, let record = byMonth[month] {
            run.insert(record, at: 0)
            guard amount(month) > amount(month - 1) else { break }
            month -= 1
        }
        return run.count >= 4 ? run : nil
    }

    // MARK: - By day

    /// Weeks "By day" reads: a year (the owner's call, 2026-10-30), so every season and every
    /// third of each month weigh in, not only the last few months.
    nonisolated static let byDayWeeks = 52
    /// Everyday expenses its window needs, and the days of history.
    nonisolated static let byDayMinimumExpenses = 20
    nonisolated static let byDayMinimumDays = 28
    /// A one-off at least this many times the window's average expense is not a habit of its
    /// weekday (a laptop on a Tuesday); the same bar as `large_tx_`.
    nonisolated static let byDayOutlierMultiplier = 4.0

    /// "By day" (the owner's request, 2026-10): on which weekdays the everyday spending
    /// happens, in which categories, and what stands out. Everyday = realized `.expense`
    /// transactions that are not a recurring charge (rent, subscriptions; loan payments are not
    /// `.expense`) and not a one-off at least 4× the window's average expense. The last 52
    /// weeks up to today, from the first transaction when the history is shorter; a weekday's
    /// average = its total ÷ how many of it the window had. The same for every granularity
    /// (shared). Card `.weekdayBars`, detail `.weekdayPattern`.
    nonisolated func generateSpendingByDay(
        baseCurrency: String,
        transactions: [Transaction],
        categories: [CustomCategory],
        firstTransactionDate: Date?,
        txDateMap: [String: Date]? = nil,
        now: Date = Date()
    ) -> Insight? {
        let calendar = AppCalendar.current
        let today = calendar.startOfDay(for: now)
        guard let windowStart = calendar.date(byAdding: .day, value: -(Self.byDayWeeks * 7 - 1), to: today) else { return nil }
        let start = max(windowStart, firstTransactionDate.map { calendar.startOfDay(for: $0) } ?? windowStart)
        guard let span = calendar.dateComponents([.day], from: start, to: today).day,
              span + 1 >= Self.byDayMinimumDays else { return nil }

        // The window's everyday expenses.
        var expenses: [(day: Date, category: String, amount: Double)] = []
        for tx in transactions where tx.type == .expense && tx.recurringSeriesId == nil && !tx.isOneOff {
            guard let date = txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date),
                  LedgerPolicyRule.isRealized(date) else { continue }
            let day = calendar.startOfDay(for: date)
            guard day >= start, day <= today else { continue }
            expenses.append((day, InsightsService.categoryKey(for: tx), resolveAmount(tx, baseCurrency: baseCurrency)))
        }
        guard expenses.count >= Self.byDayMinimumExpenses else { return nil }
        let averageExpense = expenses.reduce(0) { $0 + $1.amount } / Double(expenses.count)
        let everyday = expenses.filter { $0.amount < averageExpense * Self.byDayOutlierMultiplier }

        // Index 1...7 = `Calendar` weekday; index 0 unused.
        var days: [Date: Double] = [:]
        var weekdayTotal = [Double](repeating: 0, count: 8)
        var weekdayCategory = [[String: Double]](repeating: [:], count: 8)
        var weekdayCategoryCount = [[String: Int]](repeating: [:], count: 8)
        var categoryTotal: [String: Double] = [:]
        var thirdTotal = [Double](repeating: 0, count: 3)
        for expense in everyday {
            days[expense.day, default: 0] += expense.amount
            let weekday = calendar.component(.weekday, from: expense.day)
            weekdayTotal[weekday] += expense.amount
            thirdTotal[Self.monthThird(of: expense.day, calendar: calendar)] += expense.amount
            guard !expense.category.isEmpty else { continue }
            weekdayCategory[weekday][expense.category, default: 0] += expense.amount
            weekdayCategoryCount[weekday][expense.category, default: 0] += 1
            categoryTotal[expense.category, default: 0] += expense.amount
        }
        let total = weekdayTotal.reduce(0, +)
        guard total > 0 else { return nil }

        // How many of each weekday, and of each third of the month, the window had.
        var weekdayDays = [Int](repeating: 0, count: 8)
        var thirdDays = [Int](repeating: 0, count: 3)
        var day = start
        while day <= today {
            weekdayDays[calendar.component(.weekday, from: day)] += 1
            thirdDays[Self.monthThird(of: day, calendar: calendar)] += 1
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        var categoryByName: [String: CustomCategory] = [:]
        for category in categories { categoryByName[category.name] = category }
        func style(of key: String) -> (icon: IconSource?, color: Color) {
            let category = categoryByName[key]
            let synthetic = InsightsService.syntheticCategoryStyle(for: key)
            return (category?.iconSource ?? synthetic?.icon,
                    category.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent)
        }

        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        let weekdays: [WeekdaySpending] = order.map { weekday in
            let count = Double(max(weekdayDays[weekday], 1))
            let dayTotal = weekdayTotal[weekday]
            let items = weekdayCategory[weekday]
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(5)
                .map { key, amount -> CategoryBreakdownItem in
                    let look = style(of: key)
                    return CategoryBreakdownItem(
                        id: key, categoryName: key, amount: amount / count,
                        percentage: dayTotal > 0 ? amount / dayTotal * 100 : 0,
                        color: look.color, iconSource: look.icon, subcategories: []
                    )
                }
            return WeekdaySpending(
                id: weekday,
                name: calendar.standaloneWeekdaySymbols[weekday - 1].capitalizedFirstLetter,
                shortName: calendar.shortStandaloneWeekdaySymbols[weekday - 1],
                onPhrase: Self.onWeekdayPhrase(weekday),
                average: dayTotal / count,
                categories: Array(items)
            )
        }
        guard let busiestIndex = weekdays.indices.max(by: { weekdays[$0].average < weekdays[$1].average }) else { return nil }
        let busiest = weekdays[busiestIndex]

        // What stands out.
        var patterns: [WeekdayPatternItem] = []

        // Weekends against weekdays, per day.
        let weekendDays = Double(weekdayDays[1] + weekdayDays[7])
        let workDays = Double((2...6).reduce(0) { $0 + weekdayDays[$1] })
        if weekendDays > 0, workDays > 0 {
            let weekend = (weekdayTotal[1] + weekdayTotal[7]) / weekendDays
            let work = (2...6).reduce(0.0) { $0 + weekdayTotal[$1] } / workDays
            if weekend > 0, work > 0, max(weekend, work) / min(weekend, work) >= 1.2 {
                let weekendsLead = weekend > work
                let change = max(weekend, work) / min(weekend, work) - 1
                patterns.append(WeekdayPatternItem(
                    id: "weekends",
                    title: weekendsLead ? String(localized: "insights.byDay.weekends") : String(localized: "insights.byDay.weekdays"),
                    subtitle: String(
                        format: weekendsLead ? String(localized: "insights.byDay.vsWeekdays") : String(localized: "insights.byDay.vsWeekends"),
                        NumberDisplay.percent(change * 100, signed: true)
                    ),
                    amount: max(weekend, work),
                    icon: .sfSymbol(weekendsLead ? "sun.max.fill" : "briefcase.fill"),
                    tint: AppColors.accent
                ))
            }
        }

        // A third of the month against the rest of it, per day.
        if let third = (0..<3).max(by: { thirdTotal[$0] / Double(max(thirdDays[$0], 1)) < thirdTotal[$1] / Double(max(thirdDays[$1], 1)) }),
           thirdDays[third] > 0 {
            let restDays = (0..<3).filter { $0 != third }.reduce(0) { $0 + thirdDays[$1] }
            let restTotal = (0..<3).filter { $0 != third }.reduce(0.0) { $0 + thirdTotal[$1] }
            let average = thirdTotal[third] / Double(thirdDays[third])
            let rest = restDays > 0 ? restTotal / Double(restDays) : 0
            if rest > 0, average / rest >= 1.25 {
                let title: String
                switch third {
                case 0: title = String(localized: "insights.byDay.monthStart")
                case 1: title = String(localized: "insights.byDay.monthMiddle")
                default: title = String(localized: "insights.byDay.monthEnd")
                }
                patterns.append(WeekdayPatternItem(
                    id: "month_third_\(third)",
                    title: title,
                    subtitle: String(format: String(localized: "insights.byDay.vsRestOfMonth"), NumberDisplay.percent((average / rest - 1) * 100, signed: true)),
                    amount: average,
                    icon: .sfSymbol("calendar"),
                    tint: AppColors.accent
                ))
            }
        }

        // A category whose share of a weekday is well above its share of the whole: its best
        // weekday only, at least three times there, at least a tenth of that day.
        var standouts: [(key: String, weekday: Int, lift: Double, amount: Double)] = []
        for weekday in 1...7 where weekdayTotal[weekday] > 0 {
            for (key, amount) in weekdayCategory[weekday] {
                guard (weekdayCategoryCount[weekday][key] ?? 0) >= 3,
                      let all = categoryTotal[key], all > 0 else { continue }
                let share = amount / weekdayTotal[weekday]
                let lift = share / (all / total)
                guard share >= 0.1, lift >= 1.5 else { continue }
                standouts.append((key, weekday, lift, amount / Double(max(weekdayDays[weekday], 1))))
            }
        }
        var seen = Set<String>()
        for standout in standouts.sorted(by: { $0.lift != $1.lift ? $0.lift > $1.lift : $0.key < $1.key })
        where !seen.contains(standout.key) && seen.count < 3 {
            seen.insert(standout.key)
            let look = style(of: standout.key)
            patterns.append(WeekdayPatternItem(
                id: "category_\(standout.key)",
                title: InsightsService.categoryLabel(for: standout.key),
                subtitle: String(format: String(localized: "insights.byDay.categoryLift"),
                                 Self.onWeekdayPhrase(standout.weekday).capitalizedFirstLetter,
                                 NumberDisplay.decimal(standout.lift, fractionDigits: 1)),
                amount: standout.amount,
                icon: look.icon,
                tint: look.color
            ))
        }

        let detail = WeekdayPatternDetail(
            days: days,
            weeks: Self.byDayWeeks,
            weekdays: weekdays,
            busiestIndex: busiestIndex,
            patterns: patterns
        )
        Self.logger.debug("📅 [Insights] SpendingByDay — busiest weekday \(busiest.id) avg \(String(format: "%.0f", busiest.average), privacy: .public), \(patterns.count) patterns")
        return Insight(
            id: "spending_by_day",
            type: .spendingByDay,
            title: String(localized: "insights.byDay.title"),
            subtitle: String(format: String(localized: "insights.byDay.subtitle"), busiest.onPhrase),
            metric: InsightMetric(
                value: busiest.average,
                formattedValue: Formatting.formatCurrencySmart(busiest.average, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: nil,
            severity: .neutral,
            category: .spending,
            detailData: .weekdayPattern(detail),
            cardVisual: .weekdayBars(
                values: weekdays.map(\.average),
                highlighted: busiestIndex,
                labels: order.map { calendar.veryShortStandaloneWeekdaySymbols[$0 - 1] }
            )
        )
    }

    /// 0 for days 1 to 10, 1 for 11 to 20, 2 for the rest of the month.
    private nonisolated static func monthThird(of day: Date, calendar: Calendar) -> Int {
        min((calendar.component(.day, from: day) - 1) / 10, 2)
    }

    /// "on Saturdays", to go inside a sentence (`insights.byDay.on.<weekday>`, 1 = Sunday).
    nonisolated static func onWeekdayPhrase(_ weekday: Int) -> String {
        switch weekday {
        case 1: return String(localized: "insights.byDay.on.1")
        case 2: return String(localized: "insights.byDay.on.2")
        case 3: return String(localized: "insights.byDay.on.3")
        case 4: return String(localized: "insights.byDay.on.4")
        case 5: return String(localized: "insights.byDay.on.5")
        case 6: return String(localized: "insights.byDay.on.6")
        default: return String(localized: "insights.byDay.on.7")
        }
    }
}
