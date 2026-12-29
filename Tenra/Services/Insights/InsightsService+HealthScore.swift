//
//  InsightsService+HealthScore.swift
//  Tenra
//
//  Composite financial health score (0-100, 5 weighted components).
//

import Foundation
import SwiftUI

extension InsightsService {

    // MARK: - Financial Health Score

    /// Computes a composite 0-100 financial health score from five weighted components.
    /// Call after `generateAllInsights` once totals and period data points are available.
    /// Receives pre-captured snapshots — safe to call from Task.detached.
    /// The totals are those of `healthWindow`: full months, so the score does not drop every month
    /// until payday and jump back after it. `asOf` and `balanceAdjustment` compute the score as it
    /// stood at an earlier date (`computePreviousHealthScore`): the budget periods and the full
    /// months end at `asOf`, and the balance is the current one plus the adjustment.
    nonisolated func computeHealthScore(
        totalIncome: Double,
        totalExpenses: Double,
        latestNetFlow: Double,
        monthsInWindow: Int,
        baseCurrency: String,
        balanceFor: (String) -> Double,
        allTransactions: [Transaction],
        categories: [CustomCategory],
        recurringSeries: [RecurringSeries],
        accounts: [Account],
        preAggregated: PreAggregatedData? = nil,
        asOf now: Date = Date(),
        balanceAdjustment: Double = 0
    ) -> FinancialHealthScore {
        guard totalIncome > 0 else { return .unavailable() }

        let calendar = Calendar.current
        // Average monthly income across the data window. Used by components that
        // pair a per-month signal (recurring cost, latest net flow) with the
        // cumulative income total — without this normalisation a multi-month
        // window makes monthly signals look like a tiny fraction of "income".
        let safeMonths = max(1, monthsInWindow)
        let avgMonthlyIncome = totalIncome / Double(safeMonths)

        // --- Component 1: Savings Rate (weight 0.30) ---
        let savingsRate = (totalIncome - totalExpenses) / totalIncome * 100
        // Bounded below too, as every component: spending above income is 0, not −250.
        let savingsRateScore = Int(max(0, min(savingsRate / 20.0 * 100, 100)).rounded())

        // --- Component 2: Budget Adherence (weight 0.25) ---
        // The calendar month for monthly budgets (the owner's decision, 2026-11-10); a weekly or a
        // yearly one is held against its own period: a week's limit never held a month's spending.
        let monthStart = startOfMonth(calendar, for: now)
        // Use preAggregated O(M) lookup when available; fall back to O(N) scan
        let currentMonthAggregates: [InMemoryCategoryMonthTotal]
        if let preAggregated {
            currentMonthAggregates = preAggregated.categoryMonthTotalsInRange(from: monthStart, to: now)
        } else {
            currentMonthAggregates = Self.computeCategoryMonthTotals(
                from: allTransactions, from: monthStart, to: now, baseCurrency: baseCurrency
            )
        }
        let categoriesWithBudget = categories.filter { ($0.budgetAmount ?? 0) > 0 }
        // Index aggregates by category name once — replaces O(M²) scan
        // (categoriesWithBudget × currentMonthAggregates) with O(M) build + O(M) lookups.
        var expensesByCategoryName: [String: Double] = [:]
        expensesByCategoryName.reserveCapacity(currentMonthAggregates.count)
        for agg in currentMonthAggregates {
            expensesByCategoryName[agg.categoryName] = agg.totalExpenses
        }
        let rates = RateSnapshot()
        let onBudgetCount = categoriesWithBudget.filter { category in
            let spent = category.budgetPeriod == .monthly
                ? expensesByCategoryName[category.name] ?? 0
                : CategoryBudgetService.spent(
                    for: category, transactions: allTransactions, baseCurrency: baseCurrency,
                    from: CategoryBudgetService.legacyBudgetPeriodStart(for: category, now: now), through: now, rates: rates
                )
            return spent <= (category.budgetAmount ?? 0)
        }.count
        let totalBudgetCount = categoriesWithBudget.count
        let budgetAdherenceScore = totalBudgetCount > 0
            ? Int((Double(onBudgetCount) / Double(totalBudgetCount) * 100).rounded())
            : -1 // sentinel: exclude from weighted total when no budgets

        // --- Component 3: Recurring Ratio (weight 0.20) ---
        let incomeCategories = Set(categories.filter { $0.type == .income }.map(\.name))
        let recurringCost = recurringSeries
            .filter { $0.isActive && Self.isRecurringPayment($0, incomeCategories: incomeCategories) }
            .reduce(0.0) { $0 + seriesMonthlyEquivalent($1, baseCurrency: baseCurrency, cache: preAggregated?.seriesMonthlyEquivalents) }
        // Compare monthly recurring against the AVERAGE monthly income — using
        // cumulative `totalIncome` here would silently divide a per-month signal
        // by an N-month figure and round every score to ~100.
        let recurringRatioScore = Int(max(0, (1.0 - recurringCost / max(avgMonthlyIncome, 1)) * 100).rounded())

        // --- Component 4: Emergency Fund (weight 0.15) ---
        // Loans are liabilities — exclude them from the asset side.
        let totalBalance = accounts.filter { !$0.isLoan && $0.includeInBalance }.reduce(0.0) { $0 + Self.baseBalance(of: $1, balanceFor: balanceFor, baseCurrency: baseCurrency) }
            + balanceAdjustment
        // As `emergency_fund`: full months. Before the first one, the window's own average.
        let last3Months = Self.fullMonthTotals(
            3, transactions: allTransactions, preAggregated: preAggregated, baseCurrency: baseCurrency, now: now
        )
        let avgMonthlyExpenses = last3Months.isEmpty
            ? totalExpenses / Double(safeMonths)
            : last3Months.reduce(0.0) { $0 + $1.totalExpenses } / Double(last3Months.count)
        let monthsCovered = avgMonthlyExpenses > 0 ? totalBalance / avgMonthlyExpenses : 0
        let emergencyFundScore = Int(max(0, min(monthsCovered / 3.0 * 100, 100)).rounded())

        // --- Component 5: Cash Flow (weight 0.10) ---
        // latest month's net flow vs average monthly income — same per-month vs
        // cumulative caveat as recurring ratio above. +20% or more = 100,
        // 0% = 50, -20% or worse = 0.
        let cashflowScore: Int
        if avgMonthlyIncome > 0 {
            let netFlowRatio = latestNetFlow / avgMonthlyIncome
            cashflowScore = Int(min(100, max(0, (netFlowRatio + 0.2) / 0.4 * 100)).rounded())
        } else {
            cashflowScore = latestNetFlow >= 0 ? 50 : 0
        }

        // --- Weighted Total ---
        let total: Double
        if budgetAdherenceScore >= 0 {
            total = Double(savingsRateScore)     * 0.30
                  + Double(budgetAdherenceScore) * 0.25
                  + Double(recurringRatioScore)  * 0.20
                  + Double(emergencyFundScore)   * 0.15
                  + Double(cashflowScore)        * 0.10
        } else {
            // No budgets — redistribute 25% proportionally
            total = Double(savingsRateScore)     * 0.40
                  + Double(recurringRatioScore)  * 0.267
                  + Double(emergencyFundScore)   * 0.20
                  + Double(cashflowScore)        * 0.133
        }
        let score = Int(total.rounded())

        let (grade, gradeColor): (String, Color)
        switch score {
        case 80...100: (grade, gradeColor) = (String(localized: "insights.healthGrade.excellent"),      AppColors.Status.positive)
        case 60..<80:  (grade, gradeColor) = (String(localized: "insights.healthGrade.good"),           AppColors.accent)
        case 40..<60:  (grade, gradeColor) = (String(localized: "insights.healthGrade.fair"),           AppColors.Status.warning)
        default:       (grade, gradeColor) = (String(localized: "insights.healthGrade.needsAttention"), AppColors.Status.negative)
        }

        let netFlowPercent = avgMonthlyIncome > 0 ? (latestNetFlow / avgMonthlyIncome) * 100 : 0

        return FinancialHealthScore(
            score: score,
            grade: grade,
            gradeColor: gradeColor,
            savingsRateScore:     savingsRateScore,
            budgetAdherenceScore: max(0, budgetAdherenceScore),
            recurringRatioScore:  recurringRatioScore,
            emergencyFundScore:   emergencyFundScore,
            cashflowScore:        cashflowScore,
            savingsRatePercent:      savingsRate,
            budgetsOnTrack:          onBudgetCount,
            budgetsTotal:            totalBudgetCount,
            recurringMonthlyTotal:   recurringCost,
            recurringPercentOfIncome: avgMonthlyIncome > 0 ? (recurringCost / avgMonthlyIncome) * 100 : 0,
            monthsCovered:           monthsCovered,
            avgMonthlyExpenses:      avgMonthlyExpenses,
            avgMonthlyNetFlow:       last3Months.isEmpty
                                         ? 0
                                         : last3Months.reduce(0.0) { $0 + $1.netFlow } / Double(last3Months.count),
            totalBalance:            totalBalance,
            netFlowPercent:          netFlowPercent,
            totalIncomeWindow:       totalIncome,
            totalExpensesWindow:     totalExpenses,
            baseCurrency:            baseCurrency,
            isBudgetComponentActive: totalBudgetCount > 0,
            monthsInWindow:          safeMonths
        )
    }

    // MARK: - Window

    /// The months the score is counted over: those that are over at `asOf` and were recorded from
    /// their first day. While there is none with income (a newcomer's first weeks), all of them:
    /// the score is then as rough as the records.
    nonisolated static func healthWindow(
        _ monthPoints: [PeriodDataPoint], firstRecord: Date?, asOf now: Date = Date()
    ) -> [PeriodDataPoint] {
        let full = monthPoints.filter { point in
            point.periodEnd <= now && (firstRecord.map { $0 <= point.periodStart } ?? true)
        }
        return full.contains { $0.income > 0 } ? full : monthPoints
    }

    // MARK: - Previous Score

    /// The score as it stood at the end of last month, for the trend on the health hero: the
    /// same computation over the months that were full then (`healthWindow`), with the balance less
    /// this month's net flow. Recurring series and budgets are today's (their history is not kept).
    /// Nil when the window does not end with the current month or nothing came in before it.
    nonisolated func computePreviousHealthScore(
        monthPoints: [PeriodDataPoint],
        baseCurrency: String,
        balanceFor: (String) -> Double,
        allTransactions: [Transaction],
        categories: [CustomCategory],
        recurringSeries: [RecurringSeries],
        accounts: [Account],
        preAggregated: PreAggregatedData? = nil,
        now: Date = Date()
    ) -> Int? {
        let calendar = Calendar.current
        guard let current = monthPoints.last,
              calendar.isDate(current.periodStart, equalTo: now, toGranularity: .month),
              let lastMonthEnd = calendar.date(byAdding: .second, value: -1, to: startOfMonth(calendar, for: now))
        else { return nil }
        let earlier = Self.healthWindow(
            Array(monthPoints.dropLast()),
            firstRecord: preAggregated?.firstDate ?? Self.firstRecordDate(in: allTransactions),
            asOf: lastMonthEnd
        )
        var income = 0.0; var expenses = 0.0
        for point in earlier { income += point.income; expenses += point.expenses }
        guard income > 0 else { return nil }
        return computeHealthScore(
            totalIncome: income,
            totalExpenses: expenses,
            latestNetFlow: earlier.last?.netFlow ?? 0,
            monthsInWindow: earlier.count,
            baseCurrency: baseCurrency,
            balanceFor: balanceFor,
            allTransactions: allTransactions,
            categories: categories,
            recurringSeries: recurringSeries,
            accounts: accounts,
            preAggregated: preAggregated,
            asOf: lastMonthEnd,
            balanceAdjustment: -current.netFlow
        ).score
    }
}
