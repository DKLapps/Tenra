//
//  InsightsService+Forecasting.swift
//  Tenra
//
//  Spending forecast, balance runway, year-over-year, and income source breakdown.
//

import Foundation
import os
import SwiftUI

extension InsightsService {

    // MARK: - Forecasting Insights

    nonisolated func generateForecastingInsights(
        allTransactions: [Transaction],
        baseCurrency: String,
        snapshot: DataSnapshot,
        filteredTransactions: [Transaction]? = nil,
        preAggregated: PreAggregatedData? = nil,
        skipSharedGenerators: Bool = false,
        granularity: InsightGranularity? = nil,
        periodPoints: [PeriodDataPoint] = [],
        txDateMap: [String: Date]? = nil
    ) -> [Insight] {
        var insights: [Insight] = []

        // SpendingForecast and YoY are granularity-independent — skip when shared
        // insights already provided. (BalanceRunway merged into EmergencyFund —
        // audit 2026-07: both answered "how many months will the money last".)
        if !skipSharedGenerators {
            let accounts = snapshot.accounts.filter { !snapshot.loansPaidElsewhere.contains($0.id) }
            if let forecast = generateSpendingForecast(transactions: snapshot.transactions, recurringSeries: snapshot.recurringSeries, categories: snapshot.categories, accounts: accounts, baseCurrency: baseCurrency, preAggregated: preAggregated) {
                insights.append(forecast)
            }
            if let yoy = generateYearOverYear(transactions: snapshot.transactions, baseCurrency: baseCurrency, preAggregated: preAggregated) {
                insights.append(yoy)
            }
        }
        // IncomeSourceBreakdown is granularity-dependent — always compute.
        // `filteredTransactions` is the WINDOWED set (whole filter window), not the current
        // bucket: the generator pages across every period and narrows per page itself.
        let sourceTransactions = filteredTransactions ?? allTransactions
        if let breakdown = generateIncomeSourceBreakdown(
            allTransactions: sourceTransactions,
            categories: snapshot.categories,
            baseCurrency: baseCurrency,
            granularity: granularity,
            periodPoints: periodPoints,
            txDateMap: txDateMap
        ) {
            insights.append(breakdown)
        }
        return insights
    }

    // MARK: - Private Forecasting Sub-Generators

    /// Days of history the forecast needs, and the days its everyday pace is taken over.
    nonisolated static let forecastMinHistoryDays = 7
    nonisolated static let forecastPaceDays = 30

    /// What is spent by the end of the month: spent so far, the payments still to come this month,
    /// and the everyday pace for the days left. A series' charges are counted once, on their own
    /// day: they used to enter the average day, a share of the monthly total and the spent part at
    /// once, so rent paid on the 1st tripled. Nil in the first days of recording.
    private nonisolated func generateSpendingForecast(transactions: [Transaction], recurringSeries: [RecurringSeries], categories: [CustomCategory], accounts: [Account], baseCurrency: String, preAggregated: PreAggregatedData? = nil) -> Insight? {
        let calendar = Calendar.current
        let now = Date()
        let rates = RateSnapshot()

        // Use preAggregated O(M) lookup when available; fall back to O(N) scan
        let currentMonthData: InMemoryMonthlyTotal?
        if let preAggregated {
            currentMonthData = preAggregated.lastMonthlyTotals(1).first
        } else {
            currentMonthData = Self.computeLastMonthlyTotals(1, from: transactions, baseCurrency: baseCurrency).first
        }
        guard let month = Self.monthProjection(
            transactions: transactions, recurringSeries: recurringSeries, categories: categories, accounts: accounts,
            baseCurrency: baseCurrency, rates: rates, spentSoFar: currentMonthData?.totalExpenses ?? 0, now: now, calendar: calendar
        ) else { return nil }
        let (spentSoFar, avgDailySpend, daysRemaining, planned) = (month.spentSoFar, month.pace, month.daysLeft, month.planned)
        let projectedRemaining = avgDailySpend * Double(daysRemaining)
        let forecast = month.expenses

        // Against what a month usually brings, or this one if it already brought more: before
        // payday the income so far says nothing.
        let usual = Self.fullMonthTotals(3, transactions: transactions, preAggregated: preAggregated, baseCurrency: baseCurrency, now: now)
        let usualIncome = usual.isEmpty ? 0 : usual.reduce(0.0) { $0 + $1.totalIncome } / Double(usual.count)
        let monthlyIncome = max(currentMonthData?.totalIncome ?? 0, usualIncome)

        let severity: InsightSeverity = monthlyIncome > 0 ? (forecast > monthlyIncome ? .warning : .positive) : .neutral

        let recommendation: String
        var recommendationAmounts: [String] = []
        if monthlyIncome > 0 && forecast > monthlyIncome {
            let overrun = forecast - monthlyIncome
            let amount = Formatting.formatCurrencySmart(overrun, currency: baseCurrency)
            recommendation = String(format: String(localized: "insights.formula.spendingForecast.rec.overrun"), amount)
            recommendationAmounts = [amount]
        } else if monthlyIncome > 0 {
            let cushion = monthlyIncome - forecast
            let amount = Formatting.formatCurrencySmart(cushion, currency: baseCurrency)
            recommendation = String(format: String(localized: "insights.formula.spendingForecast.rec.onTrack"), amount)
            recommendationAmounts = [amount]
        } else {
            recommendation = String(localized: "insights.formula.spendingForecast.rec.noIncome")
        }

        let model = InsightFormulaModel(
            id: "spendingForecast",
            titleKey: "insights.formula.spendingForecast.title",
            icon: "calendar.badge.exclamationmark",
            color: severity.color,
            heroValueText: Formatting.formatCurrencySmart(forecast, currency: baseCurrency),
            heroLabelKey: "insights.formula.spendingForecast.heroLabel",
            formulaHeaderKey: "insights.formula.spendingForecast.formulaHeader",
            formulaRows: [
                InsightFormulaRow(id: "spentSoFar", labelKey: "insights.formula.spendingForecast.row.spentSoFar", value: spentSoFar, kind: .currency),
                InsightFormulaRow(id: "avgDaily", labelKey: "insights.formula.spendingForecast.row.avgDaily", value: avgDailySpend, kind: .currency),
                InsightFormulaRow(id: "daysLeft", labelKey: "insights.formula.spendingForecast.row.daysLeft", value: Double(daysRemaining), kind: .days),
                InsightFormulaRow(id: "projectedRest", labelKey: "insights.formula.spendingForecast.row.projectedRest", value: projectedRemaining, kind: .currency),
                InsightFormulaRow(id: "planned", labelKey: "insights.formula.spendingForecast.row.planned", value: planned, kind: .currency),
                InsightFormulaRow(id: "total", labelKey: "insights.formula.spendingForecast.row.total", value: forecast, kind: .currency, isEmphasised: true)
            ],
            explainerKey: "insights.formula.spendingForecast.explainer",
            recommendation: recommendation,
            baseCurrency: baseCurrency,
            recommendationAmounts: recommendationAmounts
        )

        Self.logger.debug("🔮 [Insights] SpendingForecast — spentSoFar=\(String(format: "%.0f", spentSoFar), privacy: .public), avgDaily=\(String(format: "%.0f", avgDailySpend), privacy: .public), daysLeft=\(daysRemaining), forecast=\(String(format: "%.0f", forecast), privacy: .public) \(baseCurrency, privacy: .public)")
        return Insight(
            id: "spending_forecast",
            type: .spendingForecast,
            title: String(localized: "insights.spendingForecast"),
            subtitle: String(format: NSLocalizedString("insights.daysLeft", comment: "Count with plural forms in Localizable.stringsdict"), daysRemaining),
            metric: InsightMetric(
                value: forecast,
                formattedValue: Formatting.formatCurrencySmart(forecast, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: nil,
            severity: severity,
            category: .forecasting,
            detailData: .formulaBreakdown(model),
            // Fact so far vs projected month total — the projection bar renders
            // translucent + dashed (forecast grammar).
            cardVisual: .barPair(
                previous: spentSoFar,
                current: forecast,
                color: severity == .warning ? AppColors.Status.negative : AppColors.accent,
                isProjection: true
            )
        )
    }

    /// Compares this month's expenses with the same days of the same month last year: "1 to 16
    /// December" with "1 to 16 December", never half a month with a whole one. Nil unless that
    /// month was recorded from its first day.
    private nonisolated func generateYearOverYear(transactions: [Transaction], baseCurrency: String, preAggregated: PreAggregatedData? = nil) -> Insight? {
        let calendar = Calendar.current
        let now = Date()
        guard let month = calendar.dateInterval(of: .month, for: now),
              let dayAYearAgo = calendar.date(byAdding: .year, value: -1, to: now),
              let monthAYearAgo = calendar.dateInterval(of: .month, for: dayAYearAgo),
              let firstRecord = preAggregated?.firstDate ?? Self.firstRecordDate(in: transactions),
              firstRecord <= monthAYearAgo.start,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let dayAfterThen = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: dayAYearAgo))
        else { return nil }
        // On the last day of the month, all of both.
        let isWhole = tomorrow >= month.end
        let endThen = isWhole ? monthAYearAgo.end : dayAfterThen

        // Stored days sort as text, so the walk parses no dates.
        let key: (Date) -> String = { DateFormatters.dateFormatter.string(from: $0) }
        let (thisStart, thisEnd) = (key(month.start), key(tomorrow))
        let (thenStart, thenEnd) = (key(monthAYearAgo.start), key(endThen))
        var thisExpenses = 0.0
        var lastYearExpenses = 0.0
        for tx in transactions where Self.moneyBucket(tx.type) == .expense {
            if tx.date >= thisStart && tx.date < thisEnd {
                thisExpenses += resolveAmount(tx, baseCurrency: baseCurrency)
            } else if tx.date >= thenStart && tx.date < thenEnd {
                lastYearExpenses += resolveAmount(tx, baseCurrency: baseCurrency)
            }
        }
        guard thisExpenses > 0, lastYearExpenses > 0 else { return nil }

        let delta = ((thisExpenses - lastYearExpenses) / lastYearExpenses) * 100
        guard abs(delta) > 3 else { return nil }

        let direction: TrendDirection = delta > 0 ? .up : .down
        let severity: InsightSeverity = delta <= -10 ? .positive : (delta >= 15 ? .warning : .neutral)
        // "December 2026", or "1 December – 16 December 2026" while the month runs.
        let label: (Date, Date) -> String = { start, end in
            guard !isWhole, let last = calendar.date(byAdding: .day, value: -1, to: end) else {
                return Self.monthYearFormatter.string(from: start)
            }
            if last <= start { return DateFormatters.day(start, includeYear: true) }
            return "\(DateFormatters.day(start, includeYear: false)) – \(DateFormatters.day(last, includeYear: true))"
        }
        let thisLabel = label(month.start, tomorrow)
        let lastLabel = label(monthAYearAgo.start, endThen)
        let absDelta = thisExpenses - lastYearExpenses

        let recommendation: String
        if delta <= -10 {
            recommendation = String(localized: "insights.formula.yearOverYear.rec.down")
        } else if delta >= 15 {
            recommendation = String(
                format: String(localized: "insights.formula.yearOverYear.rec.up"),
                NumberDisplay.percent(delta, fractionDigits: 1)
            )
        } else {
            recommendation = String(localized: "insights.formula.yearOverYear.rec.flat")
        }

        let model = InsightFormulaModel(
            id: "yearOverYear",
            titleKey: "insights.formula.yearOverYear.title",
            icon: "calendar.circle.fill",
            color: severity.color,
            heroValueText: String(format: "%+.1f%%", delta),
            heroLabelKey: "insights.formula.yearOverYear.heroLabel",
            formulaHeaderKey: "insights.formula.yearOverYear.formulaHeader",
            formulaRows: [
                // Row label carries the period (e.g. "June 2026"); the value column
                // shows just the amount — instead of cramming "amount — month" into one cell.
                InsightFormulaRow(
                    id: "thisMonth",
                    labelKey: "insights.formula.yearOverYear.row.thisMonth",
                    labelText: thisLabel,
                    value: thisExpenses,
                    kind: .currency
                ),
                InsightFormulaRow(
                    id: "lastYear",
                    labelKey: "insights.formula.yearOverYear.row.lastYear",
                    labelText: lastLabel,
                    value: lastYearExpenses,
                    kind: .currency
                ),
                InsightFormulaRow(id: "absDelta", labelKey: "insights.formula.yearOverYear.row.absDelta", value: absDelta, kind: .currency),
                InsightFormulaRow(id: "delta", labelKey: "insights.formula.yearOverYear.row.delta", value: delta, kind: .percent, isEmphasised: true)
            ],
            explainerKey: "insights.formula.yearOverYear.explainer",
            recommendation: recommendation,
            baseCurrency: baseCurrency
        )

        Self.logger.debug("📅 [Insights] YoY — this=\(String(format: "%.0f", thisExpenses), privacy: .public), lastYear=\(String(format: "%.0f", lastYearExpenses), privacy: .public), delta=\(String(format: "%+.1f%%", delta), privacy: .public)")
        return Insight(
            id: "year_over_year",
            type: .yearOverYear,
            title: String(localized: "insights.yearOverYear"),
            subtitle: thisLabel,
            metric: InsightMetric(
                value: thisExpenses,
                formattedValue: Formatting.formatCurrencySmart(thisExpenses, currency: baseCurrency),
                currency: baseCurrency,
                unit: nil
            ),
            trend: InsightTrend(
                direction: direction,
                changePercent: delta,
                changeAbsolute: absDelta,
                comparisonPeriod: String(localized: "insights.yearOverYear")
            ),
            severity: severity,
            category: .forecasting,
            detailData: .formulaBreakdown(model),
            cardVisual: .barPair(
                previous: lastYearExpenses,
                current: thisExpenses,
                color: direction == .up ? AppColors.Status.negative : AppColors.Status.positive,
                isProjection: false
            )
        )
    }


    // MARK: - Forecast Parts

    /// The everyday spending of a day: the last `forecastPaceDays` days, or all of them since the
    /// first record, without the series' own charges and loan payments (`plannedPayments` counts
    /// those) and without one-off payments: those the person marked (`Transaction.isOneOff`), and one
    /// larger than everything else in its category together and over a tenth of the whole window,
    /// such as rent recorded by hand or a sofa. Nil under `forecastMinHistoryDays` days of history.
    nonisolated static func everydayPace(
        transactions: [Transaction],
        baseCurrency: String,
        rates: RateSnapshot,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Double? {
        let today = calendar.startOfDay(for: now)
        guard let firstRecord = firstRecordDate(in: transactions),
              let history = calendar.dateComponents([.day], from: calendar.startOfDay(for: firstRecord), to: today).day,
              history + 1 >= forecastMinHistoryDays else { return nil }
        let days = min(history + 1, forecastPaceDays)
        guard let start = calendar.date(byAdding: .day, value: 1 - days, to: today) else { return nil }
        // Stored days sort as text.
        let (first, last) = (FastDateParser.string(from: start), FastDateParser.string(from: today))

        var byCategory: [String: [Double]] = [:]
        for tx in transactions where tx.date >= first && tx.date <= last {
            guard moneyBucket(tx.type) == .expense, tx.recurringSeriesId == nil, !tx.isOneOff, !isLoanPayment(tx) else { continue }
            byCategory[categoryKey(for: tx), default: []].append(
                resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
            )
        }
        let total = byCategory.values.reduce(0.0) { $0 + $1.reduce(0, +) }
        var everyday = total
        for amounts in byCategory.values {
            var rest = amounts.reduce(0, +)
            for amount in amounts.sorted(by: >) {
                guard amount > rest - amount, amount > total / 10 else { break }
                rest -= amount
                everyday -= amount
            }
        }
        return max(0, everyday) / Double(days)
    }

    /// Where the month ends: the one figure behind the forecast insight, the dotted end of the
    /// Analytics chart (`PeriodOverview`) and, through the pace, "Until payday". Nil while there is no
    /// pace yet (`everydayPace`).
    nonisolated static func monthProjection(
        transactions: [Transaction],
        recurringSeries: [RecurringSeries],
        categories: [CustomCategory],
        accounts: [Account],
        baseCurrency: String,
        rates: RateSnapshot,
        spentSoFar: Double,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthProjection? {
        guard let month = calendar.dateInterval(of: .month, for: now),
              let pace = everydayPace(transactions: transactions, baseCurrency: baseCurrency, rates: rates, now: now, calendar: calendar)
        else { return nil }
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        return MonthProjection(
            spentSoFar: spentSoFar,
            pace: pace,
            daysLeft: days - calendar.component(.day, from: now),
            planned: plannedPayments(
                transactions: transactions, recurringSeries: recurringSeries, categories: categories,
                accounts: accounts, baseCurrency: baseCurrency, rates: rates, after: now, before: month.end, calendar: calendar
            ),
            incomeToCome: plannedIncome(
                transactions: transactions, recurringSeries: recurringSeries, categories: categories,
                baseCurrency: baseCurrency, rates: rates, after: now, before: month.end, calendar: calendar
            )
        )
    }

    /// The income known to come after the day of `now` and before `end`: each occurrence of the
    /// active income series, and the records with a future date outside a series.
    nonisolated static func plannedIncome(
        transactions: [Transaction],
        recurringSeries: [RecurringSeries],
        categories: [CustomCategory],
        baseCurrency: String,
        rates: RateSnapshot,
        after now: Date,
        before end: Date,
        calendar: Calendar = .current
    ) -> Double {
        let incomeCategories = Set(categories.filter { $0.type == .income }.map(\.name))
        let (today, endDay) = (FastDateParser.string(from: now), FastDateParser.string(from: end))
        var total = 0.0
        for series in recurringSeries where series.isActive && series.targetAccountId == nil && incomeCategories.contains(series.category) {
            guard let start = FastDateParser.date(from: series.startDate) else { continue }
            let amount = NSDecimalNumber(decimal: series.amount).doubleValue
            var index = RecurringDateMath.firstIndex(after: now, start: start, frequency: series.frequency, calendar: calendar)
            while let day = RecurringDateMath.occurrence(index, start: start, frequency: series.frequency, calendar: calendar), day < end {
                total += rates.convert(amount, from: series.currency, to: baseCurrency) ?? 0
                index += 1
            }
        }
        for tx in transactions where tx.date > today && tx.date < endDay {
            guard moneyBucket(tx.type) == .income, tx.recurringSeriesId == nil else { continue }
            total += resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
        }
        return total
    }

    private nonisolated static func isLoanPayment(_ tx: Transaction) -> Bool {
        tx.type == .loanPayment || tx.type == .loanEarlyRepayment
    }

    /// The payments known to come after the day of `now` and before `end`, a moment of the same
    /// month's end: each charge of the active recurring payments on its own day, what is left to pay
    /// on the loans this month, and the records with a future date. A series' next charge is recorded
    /// ahead as one of those, so a series' rows are left to its schedule; a charge that came a few
    /// days early has its period, so its day does not count again.
    nonisolated static func plannedPayments(
        transactions: [Transaction],
        recurringSeries: [RecurringSeries],
        categories: [CustomCategory],
        accounts: [Account],
        baseCurrency: String,
        rates: RateSnapshot,
        after now: Date,
        before end: Date,
        calendar: Calendar = .current
    ) -> Double {
        let incomeCategories = Set(categories.filter { $0.type == .income }.map(\.name))
        let (today, endDay) = (FastDateParser.string(from: now), FastDateParser.string(from: end))
        var total = 0.0
        // The last charge made of each series, and the payments to each loan. Stored days sort as text.
        var lastCharge: [String: String] = [:]
        var loanPayments: [String: [Transaction]] = [:]
        for tx in transactions {
            if let id = tx.recurringSeriesId {
                if tx.date <= today { lastCharge[id] = max(lastCharge[id] ?? tx.date, tx.date) }
            } else if isLoanPayment(tx), let loan = tx.targetAccountId {
                loanPayments[loan, default: []].append(tx)
            }
        }
        for series in recurringSeries where series.isActive && isRecurringPayment(series, incomeCategories: incomeCategories) {
            guard let start = FastDateParser.date(from: series.startDate) else { continue }
            let amount = NSDecimalNumber(decimal: series.amount).doubleValue
            var index = RecurringDateMath.firstIndex(after: now, start: start, frequency: series.frequency, calendar: calendar)
            if let last = lastCharge[series.id].flatMap(FastDateParser.date(from:)) {
                index = max(index, RecurringDateMath.index(afterPeriodOf: last, start: start, frequency: series.frequency, calendar: calendar))
            }
            while let charge = RecurringDateMath.occurrence(index, start: start, frequency: series.frequency, calendar: calendar),
                  charge < end {
                total += rates.convert(amount, from: series.currency, to: baseCurrency) ?? 0
                index += 1
            }
        }
        let accountsById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for loan in accounts where loan.isLoan {
            guard case .unpaid(_, _, let left)? = LoanMonthStatusService.status(
                loan: loan, loanTransactions: loanPayments[loan.id] ?? [], today: now, rates: rates, accountsById: accountsById
            ) else { continue }
            total += rates.convert(left, from: loan.currency, to: baseCurrency) ?? 0
        }
        for tx in transactions where tx.date > today && tx.date < endDay {
            // A loan payment entered ahead is what the loan still asks for, counted above.
            guard moneyBucket(tx.type) == .expense, tx.recurringSeriesId == nil, tx.type != .loanPayment else { continue }
            total += resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
        }
        return total
    }

    // MARK: - Income Source Breakdown

    /// Groups income transactions by category to show income source distribution.
    ///
    /// Mirrors the paged path of `generateSpendingInsights`: for a finite granularity
    /// it builds one breakdown per period so the detail view can swipe across periods
    /// (current → back to the first transaction's period). `.allTime` — and any case
    /// where no period points were produced — falls back to a single breakdown scoped
    /// to the current bucket.
    ///
    /// `allTransactions` must be the **windowed** set (the whole filter window), not the
    /// current bucket: the pager needs every period, and narrowing happens per page here.
    nonisolated func generateIncomeSourceBreakdown(
        allTransactions: [Transaction],
        categories: [CustomCategory],
        baseCurrency: String,
        granularity: InsightGranularity? = nil,
        periodPoints: [PeriodDataPoint] = [],
        txDateMap: [String: Date]? = nil
    ) -> Insight? {
        let incomeCategories = categories.filter { $0.type == .income }

        let incomeTransactions = allTransactions.filter { Self.moneyBucket($0.type) == .income }
        guard !incomeTransactions.isEmpty else { return nil }

        // A breakdown needs at least two sources. Deposit interest is a source of its own
        // (synthetic category), so it counts even though it has no CustomCategory.
        let hasInterestSource = incomeTransactions.contains { $0.type == .depositInterestAccrual }
        guard incomeCategories.count >= 2 || (incomeCategories.count >= 1 && hasInterestSource) else { return nil }

        // Realized-only, matching the period totals (pt.income) the percentages divide by.
        // Without this a future-dated income in the current bucket inflates the breakdown
        // against its own total — the same bug the spending breakdown had.
        let resolveDate: (Transaction) -> Date? = { tx in
            txDateMap?[tx.date] ?? FastDateParser.date(from: tx.date)
        }

        var categoryByName: [String: CustomCategory] = [:]
        categoryByName.reserveCapacity(categories.count)
        for cat in categories { categoryByName[cat.name] = cat }

        let makeBreakdown: ([Transaction], Double) -> [CategoryBreakdownItem] = { txns, periodTotal in
            // Keyed via categoryKey so deposit interest groups under one locale-independent
            // source instead of whatever localized string each accrual happened to store.
            Dictionary(grouping: txns, by: { InsightsService.categoryKey(for: $0) })
                .map { catName, catTxns -> (key: String, total: Double) in
                    (key: catName, total: catTxns.reduce(0.0) { $0 + self.resolveAmount($1, baseCurrency: baseCurrency) })
                }
                .filter { !$0.key.isEmpty }
                .sorted { $0.total > $1.total }
                .map { item in
                    let cat = categoryByName[item.key]
                    // Synthetic categories (deposit interest) have no CustomCategory —
                    // fall back to the baked-in system style so they still get an icon.
                    let synthetic = InsightsService.syntheticCategoryStyle(for: item.key)
                    return CategoryBreakdownItem(
                        id: item.key,
                        categoryName: item.key,
                        amount: item.total,
                        percentage: periodTotal > 0 ? (item.total / periodTotal) * 100 : 0,
                        color: cat.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent,
                        iconSource: cat?.iconSource ?? synthetic?.icon,
                        subcategories: []
                    )
                }
        }

        // Builds the insight from a top item + the total it's a share of. Shared by both
        // paths so the hero reads identically whether or not the detail is paged.
        let makeInsight: (CategoryBreakdownItem?, Double, String, InsightDetailData) -> Insight? = { top, total, fallbackSubtitle, detail in
            guard let top else {
                // Keep the card when paging: the user can still swipe to a period that
                // has income. Without pages an empty current bucket has nothing to show.
                guard case .categoryBreakdownPaged = detail else { return nil }
                return Insight(
                    id: "income_source_breakdown",
                    type: .incomeSourceBreakdown,
                    title: String(localized: "insights.incomeSourceBreakdown"),
                    subtitle: fallbackSubtitle,
                    metric: InsightMetric(
                        value: 0,
                        formattedValue: String(localized: "insights.noIncome"),
                        currency: nil,
                        unit: nil
                    ),
                    trend: nil,
                    severity: .neutral,
                    category: .income,
                    detailData: detail
                )
            }
            let topPercent = total > 0 ? (top.amount / total) * 100 : 0
            return Insight(
                id: "income_source_breakdown",
                type: .incomeSourceBreakdown,
                title: String(localized: "insights.incomeSourceBreakdown"),
                subtitle: Self.categoryLabel(for: top.categoryName),
                metric: InsightMetric(
                    value: topPercent,
                    formattedValue: NumberDisplay.percent(topPercent),
                    currency: nil,
                    unit: nil
                ),
                trend: nil,
                severity: .neutral,
                category: .income,
                detailData: detail
            )
        }

        // ── Paged path ────────────────────────────────────────────────────────
        if let gran = granularity, gran != .allTime, !periodPoints.isEmpty {
            var incomeByKey: [String: [Transaction]] = [:]
            let keyCalendar = AppCalendar.current
            for tx in incomeTransactions {
                guard let d = resolveDate(tx), LedgerPolicyRule.isRealized(d) else { continue }
                incomeByKey[gran.groupingKey(for: d, calendar: keyCalendar), default: []].append(tx)
            }

            let pages: [PeriodCategoryBreakdown] = periodPoints.map { pt in
                PeriodCategoryBreakdown(
                    id: pt.key,
                    label: gran.headingLabel(for: pt.key),
                    total: pt.income,
                    items: makeBreakdown(incomeByKey[pt.key] ?? [], pt.income)
                )
            }

            let currentKey = gran.currentPeriodKey
            let currentIdx = periodPoints.firstIndex(where: { $0.key == currentKey }) ?? (periodPoints.count - 1)
            let currentPage = pages.indices.contains(currentIdx) ? pages[currentIdx] : pages.last

            Self.logger.debug("💼 [Insights] IncomeSourceBreakdown (paged) — periods=\(pages.count), currentIdx=\(currentIdx), currentTop='\(currentPage?.items.first?.categoryName ?? "—", privacy: .public)'")
            return makeInsight(
                currentPage?.items.first,
                currentPage?.total ?? 0,
                currentPage?.label ?? gran.headingLabel(for: currentKey),
                .categoryBreakdownPaged(CategoryBreakdownPages(periods: pages, currentIndex: currentIdx))
            )
        }

        // ── Fallback: single breakdown ────────────────────────────────────────
        // Scope to the current bucket for a finite granularity that produced no period
        // points; `.allTime` (and no granularity) uses the whole window.
        let scoped: [Transaction]
        if let gran = granularity, gran != .allTime {
            let key = gran.currentPeriodKey
            let start = gran.periodStart(for: key)
            let end = gran.periodEnd(for: key)
            scoped = incomeTransactions.filter { tx in
                guard let d = resolveDate(tx), d >= start, d < end, LedgerPolicyRule.isRealized(d) else { return false }
                return true
            }
        } else {
            scoped = incomeTransactions.filter { tx in
                guard let d = resolveDate(tx) else { return false }
                return LedgerPolicyRule.isRealized(d)
            }
        }

        let totalIncome = scoped.reduce(0.0) { $0 + resolveAmount($1, baseCurrency: baseCurrency) }
        guard totalIncome > 0 else { return nil }
        let breakdownItems = makeBreakdown(scoped, totalIncome)
        guard let top = breakdownItems.first else { return nil }

        Self.logger.debug("💼 [Insights] IncomeSourceBreakdown — \(breakdownItems.count) sources, top='\(top.categoryName, privacy: .public)' \(String(format: "%.0f%%", top.percentage), privacy: .public)")
        return makeInsight(top, totalIncome, top.categoryName, .categoryBreakdown(breakdownItems))
    }

}

/// Where the running month ends: what is spent, the payments known to come and the everyday pace for
/// the days left (`InsightsService.monthProjection`), in the base currency.
nonisolated struct MonthProjection: Equatable, Sendable {
    let spentSoFar: Double
    /// An everyday day (`InsightsService.everydayPace`).
    let pace: Double
    /// Days after today.
    let daysLeft: Int
    let planned: Double
    /// Income known to arrive before the month ends; 0 when none is known.
    let incomeToCome: Double

    var expenses: Double { spentSoFar + pace * Double(daysLeft) + planned }
}
