//
//  InsightsSectionView.swift
//  Tenra
//
//  Universal parameterised section view for Insights.
//  Replaces: IncomeInsightsSection, BudgetInsightsSection, RecurringInsightsSection,
//            SpendingInsightsSection, CashFlowInsightsSection, WealthInsightsSection.
//
//  Usage — simple section (Income, Budget, Recurring):
//      InsightsSectionView(category: .income, insights: insights, currency: currency)
//
//  Usage — section with drill-down (Spending):
//      InsightsSectionView(category: .spending, insights: insights, currency: currency)
//      onCategoryTap is handled centrally via navigationDestination in InsightsView.
//
//  Phase 29 (revised): Full chart removed from section view.
//  All sections show compact mini-chart cards on the main Insights screen.
//  Full charts appear in InsightDetailView when tapping individual insight cards.
//
//  The cards open by value: InsightsView has the navigationDestination.
//

import SwiftUI

struct InsightsSectionView: View {

    // MARK: - Properties

    let category: InsightCategory
    let insights: [Insight]
    let currency: String
    var granularity: InsightGranularity? = nil

    // MARK: - Body

    var body: some View {
        if !insights.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(category.displayName, systemImage: category.icon, style: .large)

                // ALL cards use compact mini-charts
                ForEach(insights) { insight in
                    NavigationLink(value: insight) {
                        InsightsCardView(insight: insight)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("insights.card.\(insight.id)")
                }
            }
        }
    }
}

// MARK: - Previews

#Preview("Simple — Income") {
    return NavigationStack {
        ScrollView {
            InsightsSectionView(
                category: .income,
                insights: [.mockIncomeGrowth()],
                currency: "KZT"
            )
            .padding(.vertical, AppSpacing.md)
        }
    }
}

#Preview("Spending — with drill-down") {
    return NavigationStack {
        ScrollView {
            InsightsSectionView(
                category: .spending,
                insights: [.mockTopSpending(), .mockMoM(), .mockAvgDaily()],
                currency: "KZT"
            )
            .padding(.vertical, AppSpacing.md)
        }
    }
}

#Preview("Cash Flow — compact cards only") {
    return NavigationStack {
        ScrollView {
            InsightsSectionView(
                category: .cashFlow,
                insights: [.mockCashFlow(), .mockProjectedBalance()],
                currency: "KZT"
            )
            .padding(.vertical, AppSpacing.md)
        }
    }
}

#Preview("Wealth — compact cards only") {
    return NavigationStack {
        ScrollView {
            InsightsSectionView(
                category: .wealth,
                insights: [.mockWealthBreakdown()],
                currency: "KZT"
            )
            .padding(.vertical, AppSpacing.md)
        }
    }
}
