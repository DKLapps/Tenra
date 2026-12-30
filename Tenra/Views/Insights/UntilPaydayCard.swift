//
//  UntilPaydayCard.swift
//  Tenra
//
//  "Until payday" on Analytics: how much can go out a day until the next income (DailyAllowance,
//  Ten's forecast_balance), and whether what usually goes out lasts till then. Opens "For today",
//  the insight's screen (InsightDetailView, through InsightsView's destination for an Insight): how
//  it is calculated and each payment set aside with its logo or category icon. Without a repeating
//  income it runs to the month's end and offers to name the payday (PaydaySheet). Self-contained:
//  reads the coordinator and recomputes whenever an input changes. Hidden without an account that
//  counts for today.
//

import SwiftUI

struct UntilPaydayCard: View {
    /// In the first week, without an income to run to: the question about payday in its place.
    var isFirstWeek = false

    @Environment(AppCoordinator.self) private var coordinator

    @Environment(\.amountsHidden) private var amountsHidden

    @State private var value: DailyAllowance.Value?
    @State private var showingPayday = false

    private var store: TransactionStore { coordinator.transactionStore }

    // Everything "For today" depends on (CLAUDE.md, red flag 12): the history, the accounts,
    // the subscriptions and other series before the next income, the income categories that
    // find that income, the rates, the base currency and the day.
    private struct Trigger: Equatable {
        let txVersion: Int
        let accountsVersion: Int
        let series: [RecurringSeries]
        let categoriesVersion: Int
        let ratesVersion: Int
        let baseCurrency: String
        let payday: Int?
        let goal: SpendingGoal?
        let day: Date
        let isFullyInitialized: Bool
    }

    private var trigger: Trigger {
        // Both versions are @ObservationIgnored: touch the observable arrays so `body` re-runs.
        _ = store.transactions.count
        _ = store.accounts.count
        return Trigger(
            txVersion: store.mutationVersion,
            accountsVersion: store.accountsMutationVersion,
            series: store.recurringSeries,
            categoriesVersion: store.categoriesMutationVersion,
            ratesVersion: store.currencyRatesVersion,
            baseCurrency: coordinator.transactionsViewModel.appSettings.baseCurrency,
            payday: coordinator.transactionsViewModel.appSettings.payday,
            goal: coordinator.transactionsViewModel.appSettings.spendingGoal,
            day: Calendar.current.startOfDay(for: Date()),
            isFullyInitialized: coordinator.isFullyInitialized
        )
    }

    var body: some View {
        // A ZStack, not a Group: a Group without content hands `.task` to no view, and the
        // first value would never be computed. Empty, it takes no height.
        ZStack {
            if let value {
                Group {
                    if isFirstWeek, value.income == nil { ask } else { card(value) }
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showingPayday) { PaydaySheet() }
        .task(id: trigger) {
            guard coordinator.isFullyInitialized, !store.isImporting else { return }
            let computed = await DailyAllowance.value(store: store, payday: trigger.payday)
            guard !Task.isCancelled else { return }
            withAnimation(AppAnimation.smooth) { value = computed }
        }
    }

    // MARK: - The card

    /// "Keep to … a day", while it runs (WhatIfView sets it).
    private var goal: SpendingGoal? {
        guard let goal = coordinator.transactionsViewModel.appSettings.spendingGoal,
              goal.isActive(on: Date(), currency: store.baseCurrency) else { return nil }
        return goal
    }

    private func card(_ value: DailyAllowance.Value) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            NavigationLink(value: makeInsight(for: value)) {
                HStack(alignment: .top, spacing: AppSpacing.md) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text(Self.title(until: value.income, isGoal: goal != nil))
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(AppColors.Text.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                            FormattedAmountText(
                                amount: goal?.perDay ?? value.amount, currency: value.currency,
                                fontSize: AppTypography.h3, color: AppColors.Text.primary
                            )
                            Text(String(localized: "insights.perDay"))
                                .font(AppTypography.h4)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        verdict(value)
                            .font(AppTypography.bodySmall)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, AppSpacing.xs)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(.piggyBank)
                        .resizable()
                        .scaledToFit()
                        .frame(height: AppIconSize.Tile.xl)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("insights.allowance")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.sm) { buttons(value) }
                VStack(spacing: AppSpacing.sm) { buttons(value) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    /// The income it runs to is the day named by hand (PaydaySheet), which can be changed or removed.
    private func isPaydayNamed(_ value: DailyAllowance.Value) -> Bool {
        guard let payday = coordinator.transactionsViewModel.appSettings.payday, let income = value.income else { return false }
        let calendar = Calendar.current
        return DailyAllowance.nextPayday(payday, after: calendar.startOfDay(for: Date()), calendar: calendar) == income
    }

    @ViewBuilder
    private func buttons(_ value: DailyAllowance.Value) -> some View {
        NavigationLink(value: InsightsPage.whatIf) {
            Text(String(localized: "analytics.whatIf.title")).frame(maxWidth: .infinity)
        }
        .dsButton(.primary, size: .medium)
        .accessibilityIdentifier("insights.whatIf")
        if goal != nil {
            DSButton(String(localized: "analytics.goal.remove"), appearance: .secondary, size: .medium, fullWidth: true) {
                Task {
                    await coordinator.settingsViewModel.updateSpendingGoal(nil)
                    await WidgetSnapshotBuilder.refresh(coordinator: coordinator)
                }
            }
            .accessibilityIdentifier("insights.goal.remove")
        } else if value.income == nil || isPaydayNamed(value) {
            DSButton(String(localized: value.income == nil ? "analytics.payday.set" : "analytics.payday.change"), appearance: .secondary, size: .medium, fullWidth: true) {
                showingPayday = true
            }
            .accessibilityIdentifier("insights.payday")
        }
    }

    /// "When is your payday? I'll show how much you can spend a day."
    private var ask: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                Icon("calendar", size: AppIconSize.lg)
                    .foregroundStyle(AppColors.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(String(localized: "analytics.payday.ask"))
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(String(localized: "analytics.payday.why"))
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            DSButton(String(localized: "analytics.payday.name"), fullWidth: true) { showingPayday = true }
                .accessibilityIdentifier("insights.payday")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .cardStyle()
    }

    /// What usually goes out a day and whether it lasts; before there is a usual day, what is set
    /// aside; with nothing left after the payments, how much is missing.
    @ViewBuilder
    private func verdict(_ value: DailyAllowance.Value) -> some View {
        if value.free < 0 {
            Text(String(format: String(localized: "analytics.payday.short.payments"), money(-value.free, value)))
                .foregroundStyle(AppColors.Status.warningText)
        } else if let goal {
            // "You can spend up to 9 300 ₸ a day" under the goal; more than there is, and it says so.
            let isOver = goal.perDay > value.amount
            Text(String(
                format: String(localized: isOver ? "analytics.goal.over" : "analytics.goal.upTo"), money(value.amount, value)
            ))
            .foregroundStyle(isOver ? AppColors.Status.warningText : AppColors.Text.secondary)
        } else if let usual = value.usualPerDay, let left = value.leftAtUsualPace {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(String(format: String(localized: "analytics.payday.usual"), money(usual, value)))
                    .foregroundStyle(AppColors.Text.secondary)
                Text(String(
                    format: String(localized: left < 0 ? "analytics.payday.short" : "analytics.payday.enough"),
                    money(abs(left), value)
                ))
                .foregroundStyle(left < 0 ? AppColors.Status.warningText : AppColors.Status.positiveText)
            }
        } else if value.setAside > 0 {
            Text(String(format: String(localized: "home.today.setAside"), money(value.setAside, value)))
                .foregroundStyle(AppColors.Text.secondary)
        }
    }

    private func money(_ amount: Double, _ value: DailyAllowance.Value) -> String {
        AnalyticsMoney.text(amount, currency: value.currency, hidden: amountsHidden)
    }

    /// "Until payday, 5 January" / "Until the end of the month"; "Your goal until …" with a goal.
    private static func title(until income: Date?, isGoal: Bool) -> String {
        guard let income else { return String(localized: isGoal ? "analytics.goal.monthEnd" : "analytics.payday.monthEnd") }
        return String(
            format: String(localized: isGoal ? "analytics.goal.until" : "analytics.payday.until"),
            DateFormatters.day(income, includeYear: false)
        )
    }

    // MARK: - The insight

    private func makeInsight(for value: DailyAllowance.Value) -> Insight {
        let span = Self.span(until: value.income)
        var subtitle = span
        if value.setAside > 0 {
            // The amount never breaks across lines: its group separators become non-breaking.
            let amount = Formatting.formatCurrencySmart(value.setAside, currency: value.currency)
                .replacingOccurrences(of: " ", with: "\u{00A0}")
            subtitle += "\n" + String(format: String(localized: "home.today.setAside"), amount)
        }
        return Insight(
            id: "daily_allowance",
            type: .dailyAllowance,
            title: String(localized: "home.today.title"),
            subtitle: subtitle,
            metric: InsightMetric(
                value: value.amount,
                formattedValue: Formatting.formatCurrencySmart(value.amount, currency: value.currency),
                currency: value.currency,
                unit: nil
            ),
            trend: nil,
            severity: value.amount > 0 ? .neutral : .warning,
            category: .forecasting,
            detailData: .dailyAllowance(DailyAllowanceDetail(
                formula: formula(for: value),
                payments: value.outflows.enumerated().map { .of($0.element, index: $0.offset, store: store) },
                missingRates: value.missingRates
            )),
            // While amounts are hidden, the subtitle keeps only the span.
            hiddenSubtitle: span
        )
    }

    /// "A day until your income on 28 Oct" / "A day until the end of the month".
    private static func span(until income: Date?) -> String {
        guard let income else { return String(localized: "home.today.untilMonthEnd") }
        return String(
            format: String(localized: "home.today.untilIncome"),
            DateFormatters.day(income, includeYear: false, abbreviated: true)
        )
    }

    /// How it is reached, exact (the card's figures are rounded), so the rows add up.
    private func formula(for value: DailyAllowance.Value) -> InsightFormulaModel {
        let setAside = value.outflows.reduce(0) { $0 + $1.amount }
        return InsightFormulaModel(
            id: "dailyAllowance",
            titleKey: "home.today.title",
            icon: "sun.max.fill",
            color: AppColors.accent,
            heroValueText: Formatting.formatCurrencySmart(value.amount, currency: value.currency),
            heroLabelKey: "home.today.title",
            formulaHeaderKey: "allowance.detail.how",
            formulaRows: [
                InsightFormulaRow(id: "balance", labelKey: "allowance.detail.balance", value: value.startBalance, kind: .currency),
                InsightFormulaRow(id: "setAside", labelKey: "allowance.detail.setAside", value: -setAside, kind: .currency),
                InsightFormulaRow(id: "free", labelKey: "allowance.detail.free", value: value.free, kind: .currency, isEmphasised: true),
                InsightFormulaRow(id: "days", labelKey: "allowance.detail.days", value: Double(value.days), kind: .rawText("\(value.days)")),
            ],
            explainerKey: "allowance.detail.footer",
            recommendation: "",
            baseCurrency: value.currency
        )
    }
}

extension AllowancePaymentItem {
    /// A payment with its icon, as History draws it: the subscription's or the loan bank's logo,
    /// else the category's symbol on its colour.
    static func of(_ outflow: DailyAllowance.Outflow, index: Int, store: TransactionStore) -> AllowancePaymentItem {
        var logo: IconSource?
        var category = outflow.category
        if let id = outflow.seriesId, let series = store.recurringSeries.first(where: { $0.id == id }) {
            logo = series.iconSource
            category = category ?? series.category
        } else if let id = outflow.loanAccountId {
            logo = store.accounts.first(where: { $0.id == id })?.iconSource
            category = category ?? TransactionType.loanPaymentCategoryName
        }
        let id = "\(index)-\(outflow.label)"
        if let logo, case .brandService = logo {
            return AllowancePaymentItem(id: id, label: outflow.label, date: outflow.date, amount: outflow.amount, icon: logo, tint: nil)
        }
        let style = CategoryStyleHelper.cached(
            category: category ?? "",
            type: outflow.loanAccountId != nil ? .loanPayment : .expense,
            customCategories: store.categories
        )
        return AllowancePaymentItem(
            id: id,
            label: outflow.label,
            date: outflow.date,
            amount: outflow.amount,
            icon: logo ?? .sfSymbol(style.iconName),
            tint: style.primaryColor
        )
    }
}
