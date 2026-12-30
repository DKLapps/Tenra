//
//  AllFiguresSection.swift
//  Tenra
//
//  "All the figures" on Analytics: what informs and asks for nothing, a line each, for those who
//  like numbers. A row opens the insight's own screen. What the sections above already say is not
//  repeated here (docs/domains/insights.md §The screen).
//

import SwiftUI

struct AllFiguresSection: View {
    /// The month's insights (`InsightsViewModel.steadyInsights`).
    let insights: [Insight]
    /// The insights already shown as cards that need attention.
    let shown: Set<String>
    let balance: Double
    let currency: String

    @Environment(\.amountsHidden) private var amountsHidden

    /// The list, in its order.
    static let types: [InsightType] = [
        .totalRecurringCost, .savingsRate, .incomeSourceBreakdown, .yearOverYear, .averageCheckGrowth,
        .largeTransaction, .bestMonth, .budgetUnderutilized, .accountDormancy,
    ]

    private var rows: [Insight] {
        Self.types.flatMap { type in insights.filter { $0.type == type && !shown.contains($0.id) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "analytics.figures.title"), style: .large)
            list.screenPadding()
        }
    }

    private var list: some View {
        FormSection {
            NavigationLink(value: InsightsPage.balance) {
                FigureRow(icon: "creditcard", title: String(localized: "insights.availableBalance"), note: nil) {
                    FormattedAmountText(amount: balance, currency: currency, color: AppColors.Text.primary)
                }
            }
            .buttonStyle(.plain)
            .rowDividerInset(AppIconSize.lg + AppSpacing.md)
            ForEach(rows) { insight in
                NavigationLink(value: insight) {
                    FigureRow(
                        icon: insight.type.figureIcon,
                        title: insight.title,
                        note: insight.subtitle(amountsHidden: amountsHidden)
                    ) { value(of: insight) }
                }
                .buttonStyle(.plain)
                .rowDividerInset(AppIconSize.lg + AppSpacing.md)
                .accessibilityIdentifier("insights.card.\(insight.id)")
            }
        }
    }

    @ViewBuilder
    private func value(of insight: Insight) -> some View {
        if insight.type == .yearOverYear || insight.type == .averageCheckGrowth, let change = insight.trend?.changePercent {
            // What it says is the change, not the amount.
            Text(NumberDisplay.percent(change, signed: true))
                .font(AppTypography.numbers(AppTypography.body))
                .fontWeight(.semibold)
                .foregroundStyle(AppColors.Text.primary)
        } else if let currency = insight.metric.currency {
            FormattedAmountText(amount: insight.metric.value, currency: currency, color: AppColors.Text.primary)
        } else {
            Text([insight.metric.formattedValue, insight.metric.unit].compactMap(\.self).joined(separator: " "))
                .font(AppTypography.numbers(AppTypography.body))
                .fontWeight(.semibold)
                .foregroundStyle(AppColors.Text.primary)
        }
    }
}

/// "⟳ Regular payments / a month ……… 159 400 ₸ ›".
private struct FigureRow<Value: View>: View {
    let icon: String
    let title: String
    let note: String?
    @ViewBuilder let value: () -> Value

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.xs))
            : AnyLayout(HStackLayout(spacing: AppSpacing.md))
        HStack(spacing: AppSpacing.md) {
            Icon(icon, size: AppIconSize.lg)
                .foregroundStyle(AppColors.accent)
                .frame(width: AppIconSize.lg)
                .accessibilityHidden(true)
            layout {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(title)
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.primary)
                    if let note, !note.isEmpty {
                        Text(note)
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.Text.secondary)
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                value()
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            DisclosureChevron()
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private extension InsightType {
    var figureIcon: String {
        switch self {
        case .totalRecurringCost:    "repeat"
        case .savingsRate:           "percent"
        case .incomeSourceBreakdown: "arrow.down.circle"
        case .yearOverYear:          "calendar"
        case .averageCheckGrowth:    "receipt"
        case .largeTransaction:      "creditcard.trianglebadge.exclamationmark"
        case .bestMonth:             "trophy"
        case .budgetUnderutilized:   "gauge.with.dots.needle.33percent"
        case .accountDormancy:       "hourglass"
        default:                     "chart.bar"
        }
    }
}
