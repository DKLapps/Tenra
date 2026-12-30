//
//  InsightsService+Budget.swift
//  Tenra
//
//  Budget overspend detection, projected overspend, under-utilization.
//

import Foundation
import os
import SwiftUI

extension InsightsService {

    // MARK: - Budget Insights

    /// Each budget's spent figure covers the budget's OWN period (this week, the month
    /// from its reset day, this year), never the insight granularity's window, so the
    /// result is the same for every granularity: `generateAllInsights` computes it once
    /// per refresh and shares it (`budgetInsightIDs`). Pass ALL transactions.
    nonisolated func generateBudgetInsights(
        transactions: [Transaction],
        baseCurrency: String,
        categories: [CustomCategory]
    ) -> [Insight] {
        var insights: [Insight] = []
        let categoriesWithBudget = categories.filter { $0.budgetAmount != nil && $0.type == .expense }
        guard !categoriesWithBudget.isEmpty else {
            Self.logger.debug("💼 [Insights] Budget — SKIPPED (no budget categories)")
            return insights
        }

        Self.logger.debug("💼 [Insights] Budget START — \(categoriesWithBudget.count) categories with budget")

        // One rate table for every category's walk (CLAUDE.md red flag 15).
        let rates = RateSnapshot()
        var budgetItems: [BudgetInsightItem] = []
        var overBudgetCount = 0

        for category in categoriesWithBudget {
            // Insights runs nonisolated on a background actor; it cannot read the
            // MainActor-isolated aggregate indexes, so it uses the legacy array-scan
            // path against the snapshot we were handed: O(N_tx) per budgeted category,
            // once per refresh.
            guard let progress = CategoryBudgetService.budgetProgress(
                for: category,
                transactions: transactions,
                baseCurrency: baseCurrency,
                rates: rates
            ) else {
                Self.logger.debug("   💼 \(category.name, privacy: .public): budgetProgress returned nil — SKIPPED")
                continue
            }

            let days = CategoryBudgetService.periodDays(for: category)
            // Today is still to be lived, so it is among the days left, as on Ten's budget rows.
            let daysRemaining = days.total - days.elapsed + 1
            let projectedSpend = CategoryBudgetService.projectedSpent(
                for: category, spent: progress.spent, transactions: transactions,
                baseCurrency: baseCurrency, rates: rates
            )
            let color = Color(hex: category.colorHex)

            if progress.isOverBudget { overBudgetCount += 1 }

            Self.logger.debug("   💼 \(category.name, privacy: .public): budget=\(String(format: "%.0f", progress.budgetAmount), privacy: .public), spent=\(String(format: "%.0f", progress.spent), privacy: .public), pct=\(String(format: "%.1f%%", progress.percentage), privacy: .public), over=\(progress.isOverBudget), daysLeft=\(daysRemaining), projected=\(String(format: "%.0f", projectedSpend), privacy: .public)")

            budgetItems.append(BudgetInsightItem(
                id: category.id,
                categoryName: category.name,
                budgetAmount: progress.budgetAmount,
                spent: progress.spent,
                percentage: progress.percentage,
                isOverBudget: progress.isOverBudget,
                color: color,
                daysRemaining: daysRemaining,
                projectedSpend: projectedSpend,
                iconSource: category.iconSource
            ))
        }

        // Single pass to partition budget items
        var overBudgetItems: [BudgetInsightItem] = []
        var projectedOverspendItems: [BudgetInsightItem] = []
        var underBudgetItems: [BudgetInsightItem] = []
        for item in budgetItems {
            if item.isOverBudget {
                overBudgetItems.append(item)
            } else if item.projectedSpend - item.budgetAmount > 0.01 {
                // Past a rounding of the pace: spending exactly on budget is not a risk.
                projectedOverspendItems.append(item)
            } else if item.percentage < 80 {
                // Include 0 %-spent budgets — an untouched budget has the most headroom,
                // and hiding them made the list look near-empty (only 1 category showing).
                underBudgetItems.append(item)
            }
        }

        if !overBudgetItems.isEmpty {
            // Metric = how much over budget in total (an amount), not a category count —
            // the count already lives in the subtitle, so showing it big duplicated it.
            let totalOver = overBudgetItems.reduce(0.0) { $0 + max(0, $1.spent - $1.budgetAmount) }
            insights.append(Insight(
                id: "budget_over",
                type: .budgetOverspend,
                title: String(localized: "insights.budgetOver"),
                subtitle: String(format: NSLocalizedString("insights.categoriesOverBudget", comment: "Count with plural forms in Localizable.stringsdict"), overBudgetCount),
                metric: InsightMetric(
                    value: totalOver,
                    formattedValue: Formatting.formatCurrencySmart(totalOver, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .critical,
                category: .budget,
                detailData: .budgetProgressList(budgetItems.sorted { $0.percentage > $1.percentage }),
                // Top-3 offenders — "N categories over budget" must show N bars,
                // not just the worst one.
                cardVisual: .budgetBars(
                    overBudgetItems
                        .sorted { $0.percentage > $1.percentage }
                        .prefix(3)
                        .map { item in
                            CardBudgetBar(
                                id: item.id,
                                percentage: item.percentage,
                                isOverBudget: true,
                                projectedPercentage: nil,
                                color: item.color
                            )
                        }
                )
            ))
        }

        if !projectedOverspendItems.isEmpty {
            // Metric = total projected overshoot (an amount). The category count is in
            // the subtitle, so a big "2" duplicated it.
            let totalProjectedOver = projectedOverspendItems.reduce(0.0) { $0 + max(0, $1.projectedSpend - $1.budgetAmount) }
            insights.append(Insight(
                id: "budget_projected_over",
                type: .projectedOverspend,
                title: String(localized: "insights.projectedOverspend"),
                subtitle: String(format: NSLocalizedString("insights.categoriesAtRisk", comment: "Count with plural forms in Localizable.stringsdict"), projectedOverspendItems.count),
                metric: InsightMetric(
                    value: totalProjectedOver,
                    formattedValue: Formatting.formatCurrencySmart(totalProjectedOver, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .warning,
                category: .budget,
                detailData: .budgetProgressList(projectedOverspendItems.sorted { $0.projectedSpend / $0.budgetAmount > $1.projectedSpend / $1.budgetAmount }),
                // Forecast bars: solid fact + translucent projection crossing the
                // 100% limit tick — both "where we are" and "where we're heading".
                cardVisual: .budgetBars(
                    projectedOverspendItems
                        .sorted { $0.projectedSpend / $0.budgetAmount > $1.projectedSpend / $1.budgetAmount }
                        .prefix(3)
                        .map { item in
                            CardBudgetBar(
                                id: item.id,
                                percentage: item.percentage,
                                isOverBudget: false,
                                projectedPercentage: item.budgetAmount > 0
                                    ? item.projectedSpend / item.budgetAmount * 100
                                    : nil,
                                color: item.color
                            )
                        }
                )
            ))
        }

        if !underBudgetItems.isEmpty {
            let totalHeadroom = underBudgetItems.reduce(0.0) { $0 + ($1.budgetAmount - $1.spent) }
            // Aggregate consumption across the under-budget categories — the ring
            // reads "how full these budgets are" (low = plenty left, positive frame).
            let underTotalBudget = underBudgetItems.reduce(0.0) { $0 + $1.budgetAmount }
            let underTotalSpent  = underBudgetItems.reduce(0.0) { $0 + $1.spent }
            insights.append(Insight(
                id: "budget_under",
                type: .budgetUnderutilized,
                title: String(localized: "insights.budgetHeadroom"),
                subtitle: String(format: NSLocalizedString("insights.categoriesUnderBudget", comment: "Count with plural forms in Localizable.stringsdict"), underBudgetItems.count),
                metric: InsightMetric(
                    value: totalHeadroom,
                    formattedValue: Formatting.formatCurrencySmart(totalHeadroom, currency: baseCurrency),
                    currency: baseCurrency,
                    unit: nil
                ),
                trend: nil,
                severity: .positive,
                category: .budget,
                detailData: .budgetProgressList(underBudgetItems.sorted { $0.percentage < $1.percentage }),
                // Half-gauge "spent vs budget tick" — a ring here sat next to the
                // wealth donut and read as a second donut; the gauge's track +
                // norm tick reads unambiguously as "arc hasn't reached the limit".
                cardVisual: underTotalBudget > 0
                    ? .halfGauge(value: underTotalSpent, norm: underTotalBudget, color: AppColors.Status.positive)
                    : nil
            ))
        }

        let projectedCount = projectedOverspendItems.count
        let underCount = underBudgetItems.count
        Self.logger.debug("💼 [Insights] Budget END — \(insights.count) insights, over=\(overBudgetCount), atRisk=\(projectedCount), under=\(underCount)")
        return insights
    }
}
