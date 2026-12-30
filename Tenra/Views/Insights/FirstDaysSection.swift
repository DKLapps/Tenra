//
//  FirstDaysSection.swift
//  Tenra
//
//  Analytics in the first week of recording: what is known so far (the sums since the first record,
//  the categories) and when the rest comes, instead of conclusions drawn from three days.
//

import SwiftUI

struct FirstDaysSection: View {
    /// What the first days hold, in the base currency.
    struct Summary: Equatable {
        var totals = PeriodOverview.Totals()
        /// Income and expenses recorded.
        var records = 0
        /// The largest first.
        var categories: [CategoryBreakdownItem] = []
    }

    let summary: Summary
    /// Since the first record, today counted: under `weekDays`.
    let days: Int
    let currency: String

    @Environment(AppCoordinator.self) private var coordinator
    @State private var side = PeriodOverview.Side.expenses

    static let weekDays = InsightsService.forecastMinHistoryDays

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            total.screenPadding()
            whatComes.screenPadding()
            // Categories are of what was spent.
            if side == .expenses, !summary.categories.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    SectionHeader(String(localized: "analytics.first.soFar"), style: .large)
                    FormSection {
                        ForEach(summary.categories.prefix(5)) { item in
                            SpendingShareRow(item: item, isCategory: true, share: nil, before: nil, currency: currency)
                        }
                    }
                    .screenPadding()
                }
            }
        }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            SegmentedPicker(
                title: String(localized: "analytics.side"),
                selection: $side,
                options: PeriodOverview.Side.allCases.map { (label: $0.title, value: $0) }
            )
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                FormattedAmountText(
                    amount: side.value(summary.totals), currency: currency,
                    fontSize: AppTypography.h1, fontWeight: .bold, color: AppColors.Text.primary
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(caption)
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            }
        }
    }

    /// "In the first 3 days, 5 records".
    private var caption: String {
        String(
            format: String(localized: "insights.pairFormat"),
            String(format: NSLocalizedString("analytics.first.days", comment: "Count with plural forms in Localizable.stringsdict"), days),
            String(format: NSLocalizedString("analytics.first.records", comment: "Count with plural forms in Localizable.stringsdict"), summary.records)
        )
    }

    private var whatComes: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                ParticleCreature(mood: .happy, style: .compact, accessories: coordinator.tenWardrobe.outfit())
                    .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(String(
                        format: NSLocalizedString("analytics.first.paceIn", comment: "Count with plural forms in Localizable.stringsdict"),
                        max(1, Self.weekDays - days)
                    ))
                    .font(AppTypography.bodyEmphasis)
                    .foregroundStyle(AppColors.Text.primary)
                    Text(String(localized: "analytics.first.text"))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: AppSpacing.xs) {
                ForEach(0..<Self.weekDays, id: \.self) { day in
                    Capsule()
                        .fill(day < days ? AnyShapeStyle(AppColors.accent) : AnyShapeStyle(AppColors.Background.containerStrong))
                        .frame(height: AppSpacing.xs)
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

extension FirstDaysSection.Summary {
    /// The first days are few records: read on the main actor.
    @MainActor
    static func make(transactions: [Transaction], categories: [CustomCategory], baseCurrency: String, now: Date = Date()) -> Self {
        let rates = RateSnapshot()
        let today = FastDateParser.string(from: now)
        var summary = Self()
        var byCategory: [String: Double] = [:]
        for tx in transactions where tx.date <= today {
            let bucket = InsightsService.moneyBucket(tx.type)
            guard bucket != .none else { continue }
            let amount = InsightsService.resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
            summary.records += 1
            if bucket == .income {
                summary.totals.income += amount
            } else {
                summary.totals.expenses += amount
                byCategory[InsightsService.categoryKey(for: tx), default: 0] += amount
            }
        }
        summary.categories = byCategory
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .map { key, amount in
                let style = AttentionItem.style(ofCategory: key, in: categories)
                return CategoryBreakdownItem(
                    id: key, categoryName: key, amount: amount,
                    percentage: summary.totals.expenses > 0 ? amount / summary.totals.expenses * 100 : 0,
                    color: style.tint, iconSource: style.icon, subcategories: []
                )
            }
        return summary
    }
}
