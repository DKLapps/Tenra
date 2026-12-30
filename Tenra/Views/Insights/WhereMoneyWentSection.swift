//
//  WhereMoneyWentSection.swift
//  Tenra
//
//  "Where the money went" on Analytics: the shown period's expenses by category, by merchant and
//  by weekday, each category and merchant with a bar against the largest and its difference with
//  the same days of the period before. A row opens its category; the button opens the whole list,
//  period by period.
//

import SwiftUI

struct WhereMoneyWentSection: View {
    enum Tab: String, CaseIterable {
        case categories, merchants, weekdays
    }

    /// The pass's insights for the shown period.
    let insights: [Insight]
    let overview: PeriodOverview?
    let currency: String

    @State private var tab = Tab.categories

    private static let rowLimit = 5
    private static let weekdayBarsHeight: CGFloat = 112

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "analytics.where.title"), style: .large)
            content.screenPadding()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SegmentedPicker(
                title: String(localized: "analytics.where.title"),
                selection: $tab,
                options: Tab.allCases.map { (label: $0.title, value: $0) }
            )
            switch tab {
            case .categories:
                breakdown(
                    insight(.topSpendingCategory), before: overview?.previousByCategory ?? [:],
                    empty: "analytics.where.empty", opensCategories: true
                )
            case .merchants:
                breakdown(
                    insight(.topMerchant), before: overview?.previousByMerchant ?? [:],
                    empty: "analytics.where.merchantsLater", opensCategories: false
                )
            case .weekdays:
                weekdays
            }
        }
    }

    private func insight(_ type: InsightType) -> Insight? {
        insights.first { $0.type == type }
    }

    // MARK: - Categories and merchants

    @ViewBuilder
    private func breakdown(
        _ insight: Insight?, before: [String: Double], empty: String.LocalizationValue, opensCategories: Bool
    ) -> some View {
        let items = insight?.breakdownItems ?? []
        if let insight, let largest = items.first?.amount, largest > 0 {
            FormSection {
                ForEach(items.prefix(Self.rowLimit)) { item in
                    let row = SpendingShareRow(
                        item: item,
                        isCategory: opensCategories,
                        share: item.amount / largest,
                        before: overview?.isComparable == true ? before[item.id] ?? 0 : nil,
                        currency: currency
                    )
                    NavigationLink(value: opensCategories ? InsightsPage.category(item.categoryName) : .merchant(Self.merchant(item))) { row }
                        .buttonStyle(.plain)
                        .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
                }
                allLink(insight, opensCategories: opensCategories)
            }
        } else if let insight, opensCategories {
            // Nothing in this period yet: the periods before it are a tap away.
            FormSection {
                Text(String(localized: empty))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppSpacing.md)
                allLink(insight, opensCategories: true)
            }
        } else {
            later(empty)
        }
    }

    /// What a merchant's screen opens by: a brand's point, or the name when it leads to the same
    /// merchant, else the key itself.
    private static func merchant(_ item: CategoryBreakdownItem) -> String {
        if let id = MerchantBrands.brandId(item.id),
           let group = MerchantGroupStore.shared.groups.first(where: { $0.id == id }), let point = group.members.first {
            return group.memberNames[point] ?? point
        }
        return CategorySuggestionService.normalizedMerchant(item.categoryName) == item.id ? item.categoryName : item.id
    }

    private func allLink(_ insight: Insight, opensCategories: Bool) -> some View {
        NavigationLink(value: insight) {
            HStack {
                Text(String(localized: opensCategories ? "analytics.where.allCategories" : "analytics.where.allMerchants"))
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.action)
                Spacer(minLength: 0)
                DisclosureChevron()
            }
            .padding(.vertical, AppSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("insights.card.\(insight.id)")
    }

    // MARK: - Weekdays

    @ViewBuilder
    private var weekdays: some View {
        if let insight = insight(.spendingByDay), case .weekdayPattern(let detail)? = insight.detailData {
            NavigationLink(value: insight) {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    HStack(alignment: .top) {
                        Text(insight.subtitle)
                            .font(AppTypography.bodyEmphasis)
                            .foregroundStyle(AppColors.Text.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        DisclosureChevron()
                    }
                    MiniBars(
                        values: detail.weekdays.map(\.average),
                        highlighted: detail.busiestIndex,
                        labels: detail.weekdays.map(\.shortName),
                        height: Self.weekdayBarsHeight
                    )
                    .accessibilityHidden(true)
                }
                .padding(AppSpacing.lg)
                .cardStyle()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            later("analytics.where.weekdaysLater")
        }
    }

    private func later(_ key: String.LocalizationValue) -> some View {
        Text(String(localized: key))
            .font(AppTypography.bodySmall)
            .foregroundStyle(AppColors.Text.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.lg)
            .cardStyle()
    }
}

extension WhereMoneyWentSection.Tab {
    var title: String {
        switch self {
        case .categories: String(localized: "analytics.where.categories")
        case .merchants:  String(localized: "analytics.where.merchants")
        case .weekdays:   String(localized: "analytics.where.weekdays")
        }
    }
}

extension Insight {
    /// The current period's rows of a category or merchant breakdown.
    var breakdownItems: [CategoryBreakdownItem] {
        switch detailData {
        case .categoryBreakdown(let items):
            return items
        case .categoryBreakdownPaged(let pages):
            return pages.periods.indices.contains(pages.currentIndex) ? pages.periods[pages.currentIndex].items : []
        default:
            return []
        }
    }
}

/// "Groceries ▬▬▬▬ 72 400 ₸ / −31 600 ₸".
struct SpendingShareRow: View {
    let item: CategoryBreakdownItem
    let isCategory: Bool
    /// Of the largest, 0…1; nil hides the bar.
    let share: Double?
    /// The same days of the period before; nil with nothing to compare with.
    let before: Double?
    let currency: String

    @Environment(\.amountsHidden) private var amountsHidden
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Icon(source: item.iconSource, style: .circle(
                size: AppIconSize.Tile.sm, tint: .monochrome(item.color), backgroundColor: AppColors.pale(item.color)
            ))
            .accessibilityHidden(true)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.xs))
                : AnyLayout(HStackLayout(alignment: .center, spacing: AppSpacing.md))
            layout {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text(isCategory ? CategoryDisplay.displayName(for: item.categoryName, type: .expense) : item.categoryName)
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.primary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    if let share {
                        LinearProgressBar(value: share, color: item.color, height: 6)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: AppSpacing.xxs) {
                    FormattedAmountText(amount: item.amount, currency: currency, color: AppColors.Text.primary)
                        .lineLimit(1)
                    if let before { difference(item.amount - before) }
                }
                .layoutPriority(1)
            }
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
        .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
        .accessibilityElement(children: .combine)
    }

    private func difference(_ change: Double) -> some View {
        let isSame = abs(change) < max(1, item.amount * 0.01)
        let amount = AnalyticsMoney.text(abs(change), currency: currency, hidden: amountsHidden)
        return Text(isSame ? String(localized: "analytics.where.same") : (change > 0 ? "+" : "\u{2212}") + amount)
            .font(AppTypography.caption)
            .foregroundStyle(isSame ? AppColors.Text.secondary : change > 0 ? AppColors.Status.negativeText : AppColors.Status.positiveText)
            .lineLimit(1)
    }
}
