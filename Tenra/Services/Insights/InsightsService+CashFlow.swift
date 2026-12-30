//
//  InsightsService+CashFlow.swift
//  Tenra
//

import Foundation
import os

extension InsightsService {

    // MARK: - Cash Flow from Period Points

    nonisolated func generateCashFlowInsightsFromPeriodPoints(
        periodPoints: [PeriodDataPoint],
        allTransactions: [Transaction],
        granularity: InsightGranularity,
        baseCurrency: String,
        snapshot: DataSnapshot
    ) -> [Insight] {
        guard periodPoints.count >= 2 else { return [] }

        var insights: [Insight] = []
        let currentKey = granularity.currentPeriodKey
        let latest = periodPoints.last(where: { $0.key == currentKey }) ?? periodPoints.last!

        // 1. Net cash flow, against the same days of the previous period: before payday every month
        // is in the red, and against the average of whole months it always looked like a fall.
        let before = Self.previousTotalsToDate(granularity, transactions: allTransactions, baseCurrency: baseCurrency)
        let beforeNet = before.income - before.expenses
        let hasBefore = before.income > 0 || before.expenses > 0
        // Out of the ordinary when it is behind the same day by over a tenth of what was spent then.
        let isBehind = hasBefore && latest.netFlow < beforeNet - before.expenses * 0.1
        let severity: InsightSeverity = latest.netFlow > 0 ? .positive : (latest.netFlow < 0 && isBehind ? .warning : .neutral)
        insights.append(Insight(
            id: "net_cashflow",
            type: .netCashFlow,
            title: String(localized: "insights.netCashFlow"),
            subtitle: latest.label,
            metric: InsightMetric(
                value: latest.netFlow,
                formattedValue: Formatting.formatCurrencySmart(latest.netFlow, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: hasBefore ? InsightTrend(
                direction: latest.netFlow > beforeNet ? .up : (latest.netFlow < beforeNet ? .down : .flat),
                changePercent: nil,
                changeAbsolute: latest.netFlow - beforeNet,
                comparisonPeriod: granularity.comparisonToDateName()
            ) : nil,
            severity: severity,
            category: .cashFlow,
            detailData: .periodTrend(periodPoints)
        ))

        // 2. Period records (merged best + worst — audit 2026-07: two retrospective
        // "trivia" cards collapsed into one neutral card; the detail view renders
        // both the best-10 and worst-10 rankings)
        if let best = periodPoints.max(by: { $0.netFlow < $1.netFlow }) {
            insights.append(Insight(
                id: "period_records",
                type: .bestMonth,
                title: String(localized: "insights.periodRecords"),
                subtitle: best.label,
                metric: InsightMetric(
                    value: best.netFlow,
                    formattedValue: Formatting.formatCurrencySmart(best.netFlow, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .neutral,
                category: .cashFlow,
                detailData: .periodTrend(periodPoints),
                // FULL history with min/max markers — for the records card the
                // extremes (and where they sit in time) ARE the message, so no
                // recent-tail slicing here.
                cardVisual: .sparkline(
                    points: periodPoints,
                    series: .cashFlow,
                    projectedValue: nil,
                    markExtremes: true
                )
            ))
        }

        // 4. Projected balance: what the active series and an ordinary month leave, scaled to the
        // granularity's period. Without a full month of history, without any income (someone who
        // only records spending), or without a rate for one of the currencies, there is nothing
        // honest to project: no card, so no notification either.
        let rates = RateSnapshot()
        guard let recurring = Self.monthlyRecurring(
            baseCurrency: baseCurrency, recurringSeries: snapshot.recurringSeries,
            categories: snapshot.categories, rates: rates
        ), let everyday = Self.everydayMonth(
            transactions: allTransactions, baseCurrency: baseCurrency, rates: rates
        ), recurring.income + everyday.income > 0 else { return insights }
        // Loans are liabilities: left out of "current balance" so projections stay truthful.
        let currentBalance = snapshot.accounts.filter { !$0.isLoan && $0.includeInBalance }.reduce(0.0) { $0 + Self.baseBalance(of: $1, balanceFor: snapshot.balanceFor, baseCurrency: baseCurrency) }

        let projectedPeriodMultiplier: Double
        let projectedPeriodUnit: String
        switch granularity {
        case .week:
            projectedPeriodMultiplier = 7.0 / 30.0
            projectedPeriodUnit       = String(localized: "insights.perWeek")
        case .quarter:
            projectedPeriodMultiplier = 3.0
            projectedPeriodUnit       = String(localized: "insights.perQuarter")
        case .year:
            projectedPeriodMultiplier = 12.0
            projectedPeriodUnit       = String(localized: "insights.perYear")
        case .month, .allTime:
            projectedPeriodMultiplier = 1.0
            projectedPeriodUnit       = String(localized: "insights.perMonth")
        }
        let periodRecurringNet    = (recurring.income - recurring.expenses) * projectedPeriodMultiplier
        let periodEverydayNet     = (everyday.income - everyday.expenses) * projectedPeriodMultiplier
        let projectedNetChange    = periodRecurringNet + periodEverydayNet
        let projectedBalance      = currentBalance + projectedNetChange
        let projectedMetricFormatted = projectedNetChange >= 0
            ? "+" + Formatting.formatCurrencySmart(projectedNetChange, currency: baseCurrency)
            : Formatting.formatCurrencySmart(projectedNetChange, currency: baseCurrency)

        // Critical (and pushed, InsightSignalKind) only when the money runs out because it falls.
        let pbSeverity: InsightSeverity = projectedNetChange >= 0
            ? .positive
            : (projectedBalance >= 0 ? .neutral : .critical)
        let pbRecommendation: String
        var recommendationAmounts: [String] = []
        if projectedNetChange >= 0 {
            pbRecommendation = String(localized: "insights.formula.projectedBalance.rec.growing")
        } else {
            let drop = -projectedNetChange
            let amount = Formatting.formatCurrencySmart(drop, currency: baseCurrency)
            pbRecommendation = String(format: String(localized: "insights.formula.projectedBalance.rec.dropping"), amount)
            recommendationAmounts = [amount]
        }

        let pbModel = InsightFormulaModel(
            id: "projectedBalance",
            titleKey: "insights.formula.projectedBalance.title",
            icon: "chart.line.uptrend.xyaxis.circle.fill",
            color: pbSeverity.color,
            heroValueText: Formatting.formatCurrencySmart(projectedBalance, currency: baseCurrency),
            heroLabelKey: "insights.formula.projectedBalance.heroLabel",
            formulaHeaderKey: "insights.formula.projectedBalance.formulaHeader",
            formulaRows: [
                InsightFormulaRow(id: "currentBalance", labelKey: "insights.formula.projectedBalance.row.currentBalance", value: currentBalance, kind: .currency),
                InsightFormulaRow(id: "recurringNet", labelKey: "insights.formula.projectedBalance.row.recurringNet", value: periodRecurringNet, kind: .currency),
                InsightFormulaRow(id: "everydayNet", labelKey: "insights.formula.projectedBalance.row.everydayNet", value: periodEverydayNet, kind: .currency),
                InsightFormulaRow(id: "horizon", labelKey: "insights.formula.projectedBalance.row.horizon", value: projectedPeriodMultiplier, kind: .rawText(granularity.displayName)),
                InsightFormulaRow(id: "projected", labelKey: "insights.formula.projectedBalance.row.projected", value: projectedBalance, kind: .currency, isEmphasised: true)
            ],
            explainerKey: "insights.formula.projectedBalance.explainer",
            recommendation: pbRecommendation,
            baseCurrency: baseCurrency,
            recommendationAmounts: recommendationAmounts
        )

        insights.append(Insight(
            id: "projected_balance",
            type: .projectedBalance,
            title: String(localized: "insights.projectedBalance"),
            subtitle: String(localized: "insights.recurringAndExpenses"),
            metric: InsightMetric(
                value: projectedNetChange,
                formattedValue: projectedMetricFormatted,
                currency: baseCurrency,
                unit: projectedPeriodUnit
            ),
            trend: InsightTrend(
                direction: projectedNetChange >= 0 ? .up : .down,
                changePercent: currentBalance > 0 ? (projectedNetChange / currentBalance) * 100 : nil,
                changeAbsolute: projectedNetChange,
                comparisonPeriod: String(localized: "insights.currentBalance") + ": "
                    + Formatting.formatCurrencySmart(currentBalance, currency: baseCurrency),
                hiddenComparisonPeriod: String(localized: "insights.currentBalance") + ": "
                    + Formatting.hiddenAmount(currency: baseCurrency)
            ),
            severity: pbSeverity,
            category: .cashFlow,
            detailData: .formulaBreakdown(pbModel),
            // Balance trajectory (cumulative, recent 12 periods) with a dashed
            // projection tail to the projected balance — forecast grammar.
            cardVisual: {
                let initialBalance = currentBalance - periodPoints.reduce(0.0) { $0 + $1.netFlow }
                var running = initialBalance
                let balancePoints: [PeriodDataPoint] = periodPoints.map { p in
                    running += p.netFlow
                    return PeriodDataPoint(
                        id: p.id, granularity: p.granularity, key: p.key,
                        periodStart: p.periodStart, periodEnd: p.periodEnd, label: p.label,
                        income: p.income, expenses: p.expenses, cumulativeBalance: running
                    )
                }
                let recent = Array(balancePoints.suffix(12))
                guard recent.count >= 2 else { return nil }
                return .sparkline(
                    points: recent,
                    series: .wealth,
                    projectedValue: projectedBalance,
                    markExtremes: false
                )
            }()
        ))

        return insights
    }

    // MARK: - Projection Parts

    /// Income and expenses of a month, in the base currency.
    struct MonthTotals: Equatable, Sendable {
        var income = 0.0
        var expenses = 0.0
    }

    /// How many full calendar months an ordinary month is averaged over.
    nonisolated static let everydayMonths = 3

    /// An ordinary month besides the recurring series: the rows without `recurringSeriesId` and the
    /// purchases marked as one-off,
    /// averaged over the last `everydayMonths` full calendar months that have records. The month
    /// under way is left out (its salary may still be to come), and so is the month of the first
    /// record unless it starts on day 1. The series' own rows are left out because
    /// `monthlyRecurring` counts them.
    ///
    /// Nil without one full month, or when a row's currency has no rate.
    nonisolated static func everydayMonth(
        transactions: [Transaction],
        baseCurrency: String,
        rates: RateSnapshot,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthTotals? {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let firstDay = transactions.lazy.map(\.date).filter({ !$0.isEmpty }).min() else { return nil }
        // Stored days sort as text, so the walk parses no dates. bounds[n] starts the month n back.
        let bounds = (0...everydayMonths).compactMap { back in
            calendar.date(byAdding: .month, value: -back, to: thisMonth).map(FastDateParser.string(from:))
        }
        guard bounds.count == everydayMonths + 1 else { return nil }

        var monthsWithRecords = Set<Int>()
        var totals = MonthTotals()
        for tx in transactions where tx.date < bounds[0] && tx.date >= bounds[everydayMonths] {
            let bucket = moneyBucket(tx.type)
            guard bucket != .none,
                  let back = (1...everydayMonths).first(where: { tx.date >= bounds[$0] }),
                  firstDay <= bounds[back] else { continue }
            // A month whose rows all come from series still counts as a month.
            monthsWithRecords.insert(back)
            guard tx.recurringSeriesId == nil, !tx.isOneOff else { continue }
            let resolved = resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates)
            guard !resolved.usedStaleFallback else { return nil }
            if bucket == .income { totals.income += resolved.amount } else { totals.expenses += resolved.amount }
        }
        guard !monthsWithRecords.isEmpty else { return nil }
        let months = Double(monthsWithRecords.count)
        return MonthTotals(income: totals.income / months, expenses: totals.expenses / months)
    }

    /// Income and payments of the active series in a month, each in the base currency. Nil when a
    /// series' currency has no rate: its amount as it is would count 5 000 tenge as 5 000 dollars.
    nonisolated static func monthlyRecurring(
        baseCurrency: String,
        recurringSeries: [RecurringSeries],
        categories: [CustomCategory],
        rates: RateSnapshot
    ) -> MonthTotals? {
        let incomeCategories = Set(categories.filter { $0.type == .income }.map(\.name))
        var totals = MonthTotals()
        for series in recurringSeries where series.isActive && series.targetAccountId == nil {
            guard let monthly = rates.convert(
                monthlyAmount(of: series), from: series.currency, to: baseCurrency
            ) else { return nil }
            if incomeCategories.contains(series.category) {
                totals.income += monthly
            } else {
                totals.expenses += monthly
            }
        }
        return totals
    }
}
