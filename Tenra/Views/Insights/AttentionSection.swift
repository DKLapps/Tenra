//
//  AttentionSection.swift
//  Tenra
//
//  "Worth a look" on Analytics: at most three cards (AttentionItem), each with its reason in one
//  line and what to do: the category's form for a limit, the subscription, or "It's fine"
//  (AttentionDismissals). A tap opens what it is about. In the first days of a week the week's review
//  (WeekReviewView) is one of the three. With nothing to say, one calm line.
//

import SwiftUI

struct AttentionSection: View {
    let items: [AttentionItem]
    /// How many the week's review asks; 0 without one.
    var reviewQuestions = 0

    @Environment(AppCoordinator.self) private var coordinator
    /// Here and not on its card: a card that goes while the form is open would take it along.
    @State private var limitForm: LimitForm?

    /// The category's form, opened for its limit.
    private struct LimitForm: Identifiable {
        let category: CustomCategory
        let suggested: Double?
        var id: String { category.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "analytics.attention.title"), style: .large)
            Group {
                if items.isEmpty && reviewQuestions == 0 {
                    calm
                } else {
                    ForEach(items) { AttentionCard(item: $0, onLimit: openLimit) }
                    if reviewQuestions > 0 { WeekReviewCard(questions: reviewQuestions) }
                }
            }
            .screenPadding()
        }
        .sheet(item: $limitForm) { form in
            CategoryEditView(
                categoriesViewModel: coordinator.categoriesViewModel,
                transactionsViewModel: coordinator.transactionsViewModel,
                category: form.category,
                type: form.category.type,
                onSave: { category in
                    coordinator.categoriesViewModel.updateCategory(category)
                    coordinator.transactionsViewModel.invalidateCaches()
                    limitForm = nil
                },
                onCancel: { limitForm = nil },
                prefill: form.suggested.map { AgentFormPrefill(amount: Decimal($0)) }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private func openLimit(of categoryId: String) {
        guard let category = coordinator.transactionStore.categoryById[categoryId] else { return }
        let currency = coordinator.transactionStore.baseCurrency
        let suggested = (category.budgetAmount ?? 0) > 0 ? nil : AttentionItem.suggestedLimit(
            forCategory: category.name,
            transactions: CountedMoney(accounts: coordinator.transactionStore.accounts)
                .transactions(coordinator.transactionStore.transactions),
            baseCurrency: currency, rates: RateSnapshot()
        )
        limitForm = LimitForm(category: category, suggested: suggested)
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

/// The way into the week's review: Ten has a few questions.
private struct WeekReviewCard: View {
    let questions: Int

    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        NavigationLink(value: InsightsPage.weekReview) {
            HStack(spacing: AppSpacing.md) {
                ParticleCreature(mood: .happy, style: .compact, accessories: coordinator.tenWardrobe.outfit())
                    .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(String(localized: "analytics.week.title"))
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(String(
                        format: NSLocalizedString("analytics.week.questions", comment: "Count with plural forms in Localizable.stringsdict"),
                        questions
                    ))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                DisclosureChevron()
            }
            .padding(AppSpacing.lg)
            .background(AppColors.pale(AppColors.accent), in: RoundedRectangle(cornerRadius: AppRadius.xl))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("insights.weekReview")
    }
}

private struct AttentionCard: View {
    let item: AttentionItem
    /// Opens the category's form, by its id.
    let onLimit: (String) -> Void

    @Environment(\.amountsHidden) private var amountsHidden

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            link
                .buttonStyle(.plain)
                .accessibilityIdentifier("insights.attention.\(item.kind)")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.sm) { buttons(isRow: true) }
                VStack(spacing: AppSpacing.sm) { buttons(isRow: false) }
            }
        }
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    /// A category opens its page, the rest their figures.
    @ViewBuilder
    private var link: some View {
        if item.kind == .aboveUsual {
            NavigationLink(value: InsightsPage.category(item.subject)) { summary }
        } else {
            NavigationLink(value: item.insight) { summary }
        }
    }

    private var summary: some View {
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
        }
        .contentShape(Rectangle())
    }

    // MARK: - Buttons

    @ViewBuilder
    private func buttons(isRow: Bool) -> some View {
        switch item.action {
        case .setLimit(let id), .changeLimit(let id):
            DSButton(item.action?.title ?? "", size: .medium, fullWidth: true) { onLimit(id) }
                .accessibilityIdentifier("insights.attention.action")
        case .openSubscription(let id):
            NavigationLink(value: InsightsPage.subscription(id)) {
                Text(item.action?.title ?? "").frame(maxWidth: .infinity)
            }
            .dsButton(.secondary, size: .medium)
            .accessibilityIdentifier("insights.attention.action")
        case nil:
            EmptyView()
        }
        DSButton(String(localized: "analytics.attention.fine"), appearance: .secondary, size: .medium, fullWidth: item.action == nil || !isRow) {
            withAnimation(AppAnimation.smooth) { AttentionDismissals.shared.dismiss(item) }
            AccessibilityAnnouncer.announce(String(localized: "analytics.attention.hidden"))
        }
        .accessibilityIdentifier("insights.attention.fine")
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

    private func money(_ amount: Double, _ currency: String) -> String {
        AnalyticsMoney.text(amount, currency: currency, hidden: amountsHidden)
    }
}
