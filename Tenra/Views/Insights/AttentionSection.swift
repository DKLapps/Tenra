//
//  AttentionSection.swift
//  Tenra
//
//  "Worth a look" on Analytics: at most three cards (AttentionItem), each with its reason in one
//  line; a tap opens what it is about. With nothing to say, one calm line.
//

import SwiftUI

struct AttentionSection: View {
    let items: [AttentionItem]

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "analytics.attention.title"), style: .large)
            Group {
                if items.isEmpty {
                    calm
                } else {
                    ForEach(items) { AttentionCard(item: $0) }
                }
            }
            .screenPadding()
        }
    }

    private var calm: some View {
        HStack(spacing: AppSpacing.md) {
            Icon("checkmark.circle.fill", size: AppIconSize.lg)
                .foregroundStyle(AppColors.Status.positive)
                .accessibilityHidden(true)
            Text(String(localized: "analytics.attention.calm"))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.primary)
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.lg)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

private struct AttentionCard: View {
    let item: AttentionItem

    @Environment(\.amountsHidden) private var amountsHidden

    var body: some View {
        link {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                icon
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(item.title(money))
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(item.text(money))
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
        .accessibilityIdentifier("insights.attention.\(item.kind)")
    }

    @ViewBuilder
    private var icon: some View {
        if let tint = item.tint {
            Icon(source: item.icon, style: .circle(
                size: AppIconSize.Tile.sm, tint: .monochrome(tint), backgroundColor: AppColors.pale(tint)
            ))
        } else {
            Icon(source: item.icon, size: AppIconSize.Tile.sm)
        }
    }

    /// A category opens its page, a limit its list, a price and a check their figures.
    private func link<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        let label = label()
        return Group {
            switch item.kind {
            case .aboveUsual:
                NavigationLink(value: InsightsPage.category(item.subject)) { label }
            case .overLimit, .limitAtRisk, .priceUp, .rising, .checkUp:
                NavigationLink(value: item.insight) { label }
            }
        }
    }

    private func money(_ amount: Double, _ currency: String) -> String {
        AnalyticsMoney.text(amount, currency: currency, hidden: amountsHidden)
    }
}
