//
//  ReserveSection.swift
//  Tenra
//
//  "The reserve" on Analytics: the health score with what would raise it, the cushion in months and
//  the net worth with its change over the month. None of it follows the shown period.
//

import SwiftUI

struct ReserveSection: View {
    let score: FinancialHealthScore?
    /// The month's insights (`InsightsViewModel.steadyInsights`).
    let insights: [Insight]
    let currency: String

    @Environment(\.amountsHidden) private var amountsHidden
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var cushion: Insight? { insights.first { $0.type == .emergencyFund } }
    private var netWorth: Insight? { insights.first { $0.type == .netWorth } }
    private var health: FinancialHealthScore? { score?.isAvailable == true ? score : nil }

    var body: some View {
        if health != nil || cushion != nil || netWorth != nil {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                SectionHeader(String(localized: "analytics.reserve.title"), style: .large)
                Group {
                    if let health { healthCard(health) }
                    tiles
                }
                .screenPadding()
            }
        }
    }

    // MARK: - Health

    private func healthCard(_ health: FinancialHealthScore) -> some View {
        NavigationLink(value: InsightsPage.healthScore) {
            HStack(spacing: AppSpacing.lg) {
                ProgressRing(
                    progress: Double(health.score) / 100, size: AppIconSize.Tile.xl, lineWidth: 6,
                    overrideColor: health.gradeColor, showsTrack: true
                )
                .overlay {
                    Text(String(health.score))
                        .font(AppTypography.numbers(AppTypography.h4))
                        .foregroundStyle(AppColors.Text.primary)
                        .minimumScaleFactor(0.5)
                        .padding(AppSpacing.sm)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(String(localized: "analytics.health.title"))
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(HealthRaise.text(for: health) ?? health.grade)
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                DisclosureChevron()
            }
            .padding(AppSpacing.lg)
            .cardStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(String(health.score))
        .accessibilityIdentifier("insights.healthScore")
    }

    // MARK: - Cushion and net worth

    private var tiles: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: AppSpacing.md))
            : AnyLayout(HStackLayout(spacing: AppSpacing.md))
        return layout {
            if let cushion {
                tile(cushion, icon: "checkmark.shield.fill", title: String(localized: "analytics.cushion.title")) {
                    Text(String(format: String(localized: "analytics.cushion.value"), cushion.metric.formattedValue))
                        .font(AppTypography.numbers(AppTypography.h4))
                        .foregroundStyle(AppColors.Text.primary)
                } note: {
                    Text(String(localized: "analytics.cushion.goal"))
                        .foregroundStyle(cushion.metric.value >= 3 ? AppColors.Status.positiveText : AppColors.Text.secondary)
                }
            }
            if let netWorth {
                tile(netWorth, icon: "building.columns", title: String(localized: "analytics.capital.title")) {
                    FormattedAmountText(
                        amount: netWorth.metric.value, currency: currency,
                        fontSize: AppTypography.h4, color: AppColors.Text.primary
                    )
                } note: {
                    if let change = netWorth.trend?.changeAbsolute, abs(change) >= 1 {
                        Text((change > 0 ? "+" : "\u{2212}") + String(
                            format: String(localized: "analytics.capital.month"),
                            AnalyticsMoney.text(abs(change), currency: currency, hidden: amountsHidden)
                        ))
                        .foregroundStyle(change > 0 ? AppColors.Status.positiveText : AppColors.Status.negativeText)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile<Value: View, Note: View>(
        _ insight: Insight, icon: String, title: String,
        @ViewBuilder value: () -> Value, @ViewBuilder note: () -> Note
    ) -> some View {
        NavigationLink(value: insight) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Icon(icon, size: AppIconSize.lg)
                    .foregroundStyle(AppColors.accent)
                    .accessibilityHidden(true)
                Text(title)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                value()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                note()
                    .font(AppTypography.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(AppSpacing.lg)
            .cardStyle()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("insights.card.\(insight.id)")
    }
}
