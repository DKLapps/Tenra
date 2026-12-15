//
//  AssistantReplyView.swift
//  Tenra
//
//  One assistant reply: its blocks top to bottom as the app's own cards and rows
//  (docs/domains/assistant.md §4). Figures come from the tool results by reference
//  (AgentReplyData); lists resolve back to the app's models by id, so a transaction is a
//  `TransactionCardView`, a budget a `BudgetProgressRow`, a subscription a `SubscriptionCard`
//  and an insight an `InsightsCardView`, exactly as everywhere else in the app. A block whose
//  reference does not resolve is left out. An `open` block is a way into the app's own screen
//  (AssistantDestinationView); a `confirm` block is the draft card, where the person saves what
//  the assistant prepared (AgentDraftBook). Text blocks are Markdown in a grey reply bubble
//  (AssistantText, DesignKit's `MessageBubble(markdown:)`), the cards under it, never inside;
//  while the reply streams, its text shows in the bubble as it is written (AssistantStreamingReply).
//

import SwiftUI

struct AssistantReplyView: View {
    let reply: AgentReply
    let results: [String: JSONValue]
    var drafts: AgentDraftBook?
    @Environment(AppCoordinator.self) private var coordinator
    /// Bumped once the logos of the text's capsules are in memory, so they are drawn again.
    @State private var logosLoaded = 0

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ForEach(Array(reply.blocks.enumerated()), id: \.offset) { index, block in
                AssistantBlockView(block: block, results: results, drafts: drafts)
                    .cascadeIn(index: index)
            }
        }
        .inlineTokens { [logosLoaded] url in
            _ = logosLoaded
            return AssistantInlineTokens(store: coordinator.transactionStore, results: results).token(for: url)
        }
        .task(id: reply.blocks.count) { await loadLogos() }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The capsules' logos that are not in memory yet; text without capsules loads nothing.
    private func loadLogos() async {
        let texts = reply.blocks.compactMap { block -> String? in
            if case .text(let text) = block { return text }
            return nil
        }
        let brands = AssistantInlineTokens.brands(in: texts, store: coordinator.transactionStore)
            .filter { LogoService.shared.cachedLogo(brandName: $0) == nil }
        guard !brands.isEmpty else { return }
        for brand in brands {
            _ = await LogoService.shared.logoImage(brandName: brand)
        }
        logosLoaded += 1
    }
}

private struct AssistantBlockView: View {
    let block: AgentBlock
    let results: [String: JSONValue]
    let drafts: AgentDraftBook?

    var body: some View {
        switch block {
        case .text(let text):
            AssistantText(text)
        case .metric(let label, let source, let path, let trendPath, let seriesPath):
            if let metric = AgentReplyData.metric(label: label, source: source, path: path, trendPath: trendPath, results: results) {
                AssistantMetricCard(
                    metric: metric,
                    series: seriesPath.flatMap { AgentReplyData.series(source: source, path: $0, results: results) }
                )
            }
        case .breakdown(let title, let source, let path):
            if let chart = AgentReplyData.chart(source: source, path: path, results: results), !chart.isTimeline {
                AssistantBreakdownCard(title: title, chart: chart)
            }
        case .compare(let title, let source):
            if let comparison = AgentReplyData.comparison(source: source, results: results) {
                AssistantCompareCard(title: title, comparison: comparison)
            }
        case .callout(let tone, let text):
            AssistantCallout(tone: tone, text: text)
        case .timeline(let title, let source):
            if let forecast = AgentReplyData.forecast(source: source, results: results), !forecast.obligations.isEmpty {
                AssistantTimelineCard(title: title, forecast: forecast)
            }
        case .goals(let source, let goalIds):
            AssistantGoalsList(ids: AgentReplyData.goalIds(source: source, only: goalIds, results: results))
        case .heatmap(let title, let source, let path):
            if let days = AgentReplyData.dayMap(source: source, path: path, results: results) {
                AssistantHeatmapCard(title: title, days: days)
            }
        case .chart(let kind, let title, let source, let path):
            if let chart = AgentReplyData.chart(source: source, path: path, results: results) {
                AssistantChartCard(kind: kind, title: title, chart: chart)
            }
        case .transactions(let title, let source):
            AssistantTransactionsCard(title: title, ids: AgentReplyData.transactionIds(source: source, results: results))
        case .budgets(let source, let categoryIds):
            AssistantBudgetsList(categoryIds: AgentReplyData.budgetCategoryIds(source: source, only: categoryIds, results: results))
        case .recurring(let source):
            AssistantRecurringList(ids: AgentReplyData.recurringIds(source: source, results: results))
        case .insight(_, let insightId):
            AssistantInsightCard(insightId: insightId)
        case .open(let destination, _, let label) where destination == .appReview:
            AssistantReviewLink(label: label, url: AssistantReviewLink.url, systemImage: "star.bubble")
        case .open(let destination, _, let label) where destination == .manageSubscription:
            AssistantReviewLink(label: label, url: AssistantReviewLink.subscriptionsURL, systemImage: "creditcard")
        case .open(let destination, let targetId, let label):
            if let route = AssistantRoute(destination: destination, targetId: targetId) {
                AssistantOpenLink(route: route, label: label)
            }
        case .create(let kind, let prefill, let label):
            AssistantOpenLink(route: .create(kind, prefill), label: label)
        case .confirm(let draftId):
            if let drafts, let draft = drafts.drafts[draftId] {
                if let plan = draft.plan {
                    AssistantPlanCard(book: drafts, draftId: draft.id, plan: plan)
                } else {
                    AssistantDraftCard(book: drafts, draft: draft)
                }
            }
        case .forecast(let source):
            if let forecast = AgentReplyData.forecast(source: source, results: results) {
                AssistantForecastCard(forecast: forecast)
            }
        case .unsupported:
            EmptyView()
        }
    }
}

// MARK: - Text

/// A text block: Ten's reply bubble, its Markdown read into headings, paragraphs, lists and
/// notes by DesignKit's `MessageBubble(markdown:)` (8.9.0); the text is selectable.
struct AssistantText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        MessageBubble(markdown: text, role: .incoming)
    }
}

/// The reply's text while the model writes it; the finished reply takes its place, cards and all.
struct AssistantStreamingReply: View {
    let texts: [String]
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
                AssistantText(text)
            }
        }
        // Capsules from the store at once; a figure shows its words until the reply is done.
        .inlineTokens { url in
            AssistantInlineTokens(store: coordinator.transactionStore, results: [:]).token(for: url)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Metric

private struct AssistantMetricCard: View {
    let metric: AgentReplyData.Metric
    /// The periods under the figure, oldest first; nil without a series.
    var series: [Double]? = nil

    var body: some View {
        if let series {
            MetricCard(title: metric.label, subtitle: "", value: value, unit: unit, trend: trend, chartPlacement: .bottom) {
                Sparkline(values: series, coloring: .solid(metric.isExpense ? AppColors.Status.negative : AppColors.accent))
            }
        } else {
            MetricCard(title: metric.label, subtitle: "", value: value, unit: unit, trend: trend)
        }
    }

    private var value: MetricCardValue {
        switch metric.value {
        case .amount(let amount, let currency): .amount(amount, currency: currency)
        case .percent(let percent): .text(NumberDisplay.decimal(percent, fractionDigits: 0...1))
        case .count(let count): .text(NumberDisplay.decimal(count, fractionDigits: 0))
        }
    }

    private var unit: String? {
        if case .percent = metric.value { return "%" }
        return nil
    }

    private var trend: MetricCardTrend? {
        guard let change = metric.changePercent else { return nil }
        let direction: TrendBadge.Direction = change > 0 ? .up : change < 0 ? .down : .flat
        // Spending that grows is bad news: red up, green down.
        let color: Color? = metric.isExpense
            ? (change > 0 ? AppColors.Status.negative : change < 0 ? Color.income : nil)
            : nil
        return MetricCardTrend(direction: direction, changePercent: change, color: color)
    }
}

// MARK: - Breakdown, compare, callout

/// Shares of a whole on one bar (`HeroProportionBar`), its legend naming each with its share
/// and amount: the five largest, the rest as one "Other".
private struct AssistantBreakdownCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let title: String
    let chart: AgentReplyData.Chart

    private static let segmentLimit = 5

    var body: some View {
        AssistantCard(title) {
            // A piece of the card's section pads itself (AssistantCard).
            HeroProportionBar(segments: segments, currency: chart.currency)
                .padding(.vertical, AppSpacing.md)
        }
    }

    private var segments: [DonutSlice] {
        let positive = chart.groups.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        let total = positive.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        let style = AssistantGroupStyle(categories: coordinator.transactionStore.categories)
        var slices = positive.prefix(Self.segmentLimit).map { group in
            DonutSlice(id: group.id, amount: group.value, color: style.color(group),
                       label: style.name(group), percentage: group.value / total * 100)
        }
        let rest = positive.dropFirst(Self.segmentLimit).reduce(0) { $0 + $1.value }
        if rest > 0 {
            slices.append(DonutSlice(id: "other", amount: rest, color: AppColors.Text.tertiary,
                                     label: String(localized: "insights.other"), percentage: rest / total * 100))
        }
        return slices
    }
}

/// Two periods side by side with the change (`ComparisonCard`), then the groups that moved
/// most, each with its total now, what it was and its change.
private struct AssistantCompareCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let title: String?
    let comparison: AgentReplyData.Comparison

    private static let rowLimit = 5

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ComparisonCard(
                previousLabel: Self.periodLabel(from: comparison.previousFrom, to: comparison.previousTo),
                previousAmount: comparison.previousTotal,
                currentLabel: Self.periodLabel(from: comparison.currentFrom, to: comparison.currentTo),
                currentAmount: comparison.currentTotal,
                currency: comparison.currency,
                increaseIsGood: !comparison.isExpense
            )
            if !comparison.groups.isEmpty {
                AssistantCard(title) {
                    ForEach(comparison.groups.prefix(Self.rowLimit)) { group in
                        row(group)
                    }
                }
            }
        }
    }

    private func row(_ group: AgentReplyData.ChartGroup) -> some View {
        let style = AssistantGroupStyle(categories: coordinator.transactionStore.categories)
        let previous = group.previous ?? 0
        let change: Double? = previous != 0 ? (group.value - previous) / previous * 100 : nil
        let direction: TrendBadge.Direction = group.value > previous ? .up : group.value < previous ? .down : .flat
        let bad = comparison.isExpense ? direction == .up : direction == .down
        let color: Color? = direction == .flat ? nil : (bad ? AppColors.Status.negative : Color.income)
        let was = String(format: String(localized: "assistant.compare.was"),
                         Formatting.formatCurrencySmart(previous, currency: comparison.currency))
        return AmountRow(
            style.name(group),
            leading: .tinted(style.icon(group), style.color(group)),
            value: .amount(group.value, caption: was),
            currency: comparison.currency
        ) {
            TrendBadge(direction: direction, changePercent: change, color: color)
        }
    }

    /// A whole month as its name ("October"), any other span as its two days.
    static func periodLabel(from: String, to: String) -> String {
        guard let start = FastDateParser.date(from: from), let end = FastDateParser.date(from: to) else { return from }
        let calendar = Calendar.current
        let thisYear = calendar.isDate(start, equalTo: Date(), toGranularity: .year)
        if calendar.component(.day, from: start) == 1, calendar.isDate(start, equalTo: end, toGranularity: .month) {
            let format: Date.FormatStyle = thisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year()
            return start.formatted(format)
        }
        return DateFormatters.day(start, includeYear: !thisYear, abbreviated: true)
            + " – " + DateFormatters.day(end, includeYear: !thisYear, abbreviated: true)
    }
}

/// A conclusion or a tip on its own banner; its ten: links show their words.
private struct AssistantCallout: View {
    let tone: AgentCalloutTone
    let text: String

    var body: some View {
        StatusBanner(Self.plain(text), status: status)
    }

    private var status: StatusBanner.Status {
        switch tone {
        case .ok: .positive
        case .tip: .info
        case .warning: .warning
        }
    }

    /// The Markdown's words: links keep their own words, emphasis marks go.
    static func plain(_ markdown: String) -> String {
        guard let attributed = try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) else { return markdown }
        return String(attributed.characters)
    }
}

/// Payments ahead from a forecast, one schedule row each, by date.
private struct AssistantTimelineCard: View {
    let title: String?
    let forecast: AgentReplyData.Forecast

    private static let limit = 8

    var body: some View {
        AssistantCard(title ?? String(format: String(localized: "assistant.forecast.obligations"), untilText)) {
            ForEach(Array(forecast.obligations.prefix(Self.limit).enumerated()), id: \.offset) { _, obligation in
                ScheduleRow(
                    title: obligation.label,
                    subtitle: day(obligation.date),
                    amount: obligation.amount,
                    currency: forecast.currency,
                    isDone: false
                )
            }
        }
    }

    private var untilText: String {
        FastDateParser.date(from: forecast.until).map { DateFormatters.day($0, includeYear: false) } ?? forecast.until
    }

    private func day(_ date: String) -> String {
        FastDateParser.date(from: date).map { DateFormatters.day($0, includeYear: false, abbreviated: true) } ?? date
    }
}

/// Goals as their cards, as on the Goals screen; a tap opens the goal.
private struct AssistantGoalsList: View {
    @Environment(AppCoordinator.self) private var coordinator

    let ids: [String]

    var body: some View {
        let store = coordinator.goalStore
        let today = Date()
        VStack(spacing: AppSpacing.md) {
            ForEach(ids, id: \.self) { id in
                if let goal = store.goals.first(where: { $0.id == id }) {
                    NavigationLink(value: AssistantRoute.goal(goal.id)) {
                        GoalCard(
                            goal: goal,
                            status: store.status(for: goal, today: today),
                            accountName: store.followsAccount(goal)
                                ? coordinator.transactionStore.accounts.first { $0.id == goal.linkedAccountId }?.name
                                : nil
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Days of a period tinted by their totals.
private struct AssistantHeatmapCard: View {
    let title: String
    let days: AgentReplyData.DayMap

    var body: some View {
        AssistantCard(title) {
            CalendarHeatmap(
                values: days.values,
                weeks: days.weeks,
                color: days.isExpense ? AppColors.Status.negative : Color.income,
                valueFormat: .currency(days.currency),
                today: days.lastDay,
                calendar: AppCalendar.current
            )
            .padding(.vertical, AppSpacing.md)
        }
    }
}

/// A group's name, icon and colour: a category keeps its own, a loan payment or deposit
/// interest the system style Insights gives them, a merchant takes the accent.
private struct AssistantGroupStyle {
    let categories: [CustomCategory]

    func name(_ group: AgentReplyData.ChartGroup) -> String {
        categories.first { $0.id == group.id }?.name ?? group.label
    }

    func color(_ group: AgentReplyData.ChartGroup) -> Color {
        if let category = categories.first(where: { $0.id == group.id }) { return Color(hex: category.colorHex) }
        return InsightsService.syntheticCategoryStyle(for: group.id)?.color ?? AppColors.accent
    }

    func icon(_ group: AgentReplyData.ChartGroup) -> IconSource? {
        categories.first { $0.id == group.id }?.iconSource ?? InsightsService.syntheticCategoryStyle(for: group.id)?.icon
    }
}

// MARK: - Chart

private struct AssistantChartCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let kind: AgentChartKind
    let title: String
    let chart: AgentReplyData.Chart

    private static let rowLimit = 6

    var body: some View {
        AssistantCard(title) {
            if chart.isTimeline {
                timeline
            } else {
                if kind == .donut {
                    MiniDonut(slices: DonutSlice.from(items))
                        .frame(width: AppIconSize.Tile.xxxl, height: AppIconSize.Tile.xxxl)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppSpacing.md)
                }
                ForEach(items.prefix(Self.rowLimit)) { item in
                    CategoryBreakdownRow(item: item, currency: chart.currency)
                }
            }
        }
    }

    // MARK: Timeline

    /// Periods (months, weeks) as DesignKit's trend chart: a line when the reply asks for one,
    /// bars otherwise (a donut of periods says nothing). A tap shows a period's amount.
    @ViewBuilder
    private var timeline: some View {
        // A piece of the card's section pads itself (AssistantCard).
        Group {
            if kind == .line {
                LineChart(dataPoints: timelinePoints, series: timelineSeries, valueFormat: .currency(chart.currency))
            } else {
                BarChart(dataPoints: timelinePoints, series: timelineSeries, valueFormat: .currency(chart.currency))
            }
        }
        .padding(.vertical, AppSpacing.md)
    }

    private static let seriesId = "value"

    private var timelinePoints: [ChartValuePoint] {
        chart.groups.map { group in
            ChartValuePoint(
                label: group.id,
                axisLabel: axisLabel(group),
                title: periodLabel(group),
                isPartial: isUnfinished(group),
                values: [Self.seriesId: group.value]
            )
        }
    }

    /// The accent; green and red around zero when a period went below it (a net flow).
    private var timelineSeries: ChartSeries<ChartValuePoint> {
        let signed = chart.groups.contains { $0.value < 0 }
        return .keyed(
            Self.seriesId,
            name: title,
            coloring: signed ? .signed(positive: Color.income, negative: AppColors.Status.negative) : .solid(AppColors.accent),
            baseline: signed ? .signed : .zero
        )
    }

    /// This month or this week ("2026-10", a week's first day): not over, so its bar fades and
    /// the banner says "so far".
    private func isUnfinished(_ group: AgentReplyData.ChartGroup) -> Bool {
        let calendar = Calendar.current
        let now = Date()
        if group.id.count == 7, let month = FastDateParser.date(from: group.id + "-01") {
            return calendar.isDate(month, equalTo: now, toGranularity: .month)
        }
        if let weekStart = FastDateParser.date(from: group.id),
           let end = calendar.date(byAdding: .day, value: 7, to: weekStart) {
            return weekStart <= now && now < end
        }
        return false
    }

    /// "2026-10" → "Oct"; a week's first day → "13.10" (the locale's order).
    private func axisLabel(_ group: AgentReplyData.ChartGroup) -> String {
        if group.id.count == 7, let month = FastDateParser.date(from: group.id + "-01") {
            return month.formatted(.dateTime.month(.abbreviated))
        }
        if let day = FastDateParser.date(from: group.id) {
            return day.formatted(.dateTime.day().month(.defaultDigits))
        }
        return group.label
    }

    /// Each group as a breakdown item: a category keeps its own icon and colour, a loan payment
    /// or deposit interest (no `CustomCategory`) the system style Insights gives them, a merchant
    /// takes the accent.
    private var items: [CategoryBreakdownItem] {
        let categories = coordinator.transactionStore.categories
        let total = chart.groups.reduce(0) { $0 + max($1.value, 0) }
        return chart.groups.map { group in
            let category = categories.first { $0.id == group.id }
            let synthetic = category == nil ? InsightsService.syntheticCategoryStyle(for: group.id) : nil
            return CategoryBreakdownItem(
                id: group.id,
                categoryName: category?.name ?? periodLabel(group),
                amount: group.value,
                percentage: total > 0 ? group.value / total * 100 : 0,
                color: category.map { Color(hex: $0.colorHex) } ?? synthetic?.color ?? AppColors.accent,
                iconSource: category?.iconSource ?? synthetic?.icon,
                subcategories: []
            )
        }
    }

    /// "2026-10" → "October 2026"; a week's first day → a day date; anything else as it is.
    private func periodLabel(_ group: AgentReplyData.ChartGroup) -> String {
        guard chart.isTimeline else { return group.label }
        if group.id.count == 7, let month = FastDateParser.date(from: group.id + "-01") {
            return month.formatted(.dateTime.month(.wide).year())
        }
        if let day = FastDateParser.date(from: group.id) {
            return DateFormatters.day(day, includeYear: false)
        }
        return group.label
    }
}

// MARK: - Lists

private struct AssistantTransactionsCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let title: String?
    let ids: [String]

    private static let rowLimit = 8

    var body: some View {
        let store = coordinator.transactionStore
        let transactions = ids.prefix(Self.rowLimit).compactMap { store.transactionById[$0] }
        if !transactions.isEmpty {
            AssistantCard(title) {
                ForEach(transactions) { transaction in
                    TransactionCardView(
                        transaction: transaction,
                        currency: transaction.currency,
                        styleData: CategoryStyleHelper.cached(
                            category: transaction.category,
                            type: transaction.type,
                            customCategories: store.categories
                        ),
                        sourceAccount: transaction.accountId.flatMap { store.accountById[$0] },
                        targetAccount: transaction.targetAccountId.flatMap { store.accountById[$0] }
                    )
                }
            }
        }
    }
}

private struct AssistantBudgetsList: View {
    @Environment(AppCoordinator.self) private var coordinator

    let categoryIds: [String]

    var body: some View {
        let store = coordinator.transactionStore
        let service = CategoryBudgetService(store: store)
        VStack(spacing: AppSpacing.md) {
            ForEach(categoryIds, id: \.self) { id in
                if let category = store.categories.first(where: { $0.id == id }),
                   let progress = service.budgetProgress(for: category) {
                    BudgetProgressRow(
                        item: BudgetInsightItem(
                            id: category.id,
                            categoryName: category.name,
                            budgetAmount: progress.budgetAmount,
                            spent: progress.spent,
                            percentage: progress.percentage,
                            isOverBudget: progress.isOverBudget,
                            color: Color(hex: category.colorHex),
                            daysRemaining: daysRemaining(category, service: service),
                            projectedSpend: progress.spent,
                            iconSource: category.iconSource
                        ),
                        currency: store.baseCurrency
                    )
                }
            }
        }
    }

    private func daysRemaining(_ category: CustomCategory, service: CategoryBudgetService) -> Int {
        let calendar = Calendar.current
        let start = service.budgetPeriodStart(for: category)
        let component: Calendar.Component = switch category.budgetPeriod {
        case .weekly: .weekOfYear
        case .monthly: .month
        case .yearly: .year
        }
        guard let end = calendar.date(byAdding: component, value: 1, to: start) else { return 0 }
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: end).day ?? 0)
    }
}

private struct AssistantRecurringList: View {
    @Environment(AppCoordinator.self) private var coordinator

    let ids: [String]

    private static let rowLimit = 8

    var body: some View {
        let store = coordinator.transactionStore
        let series = ids.prefix(Self.rowLimit).compactMap { id in store.recurringSeries.first { $0.id == id } }
        VStack(spacing: AppSpacing.md) {
            ForEach(series) { item in
                SubscriptionCard(
                    subscription: item,
                    nextChargeDate: store.nextChargeDate(for: item.id),
                    baseCurrency: store.baseCurrency
                )
            }
        }
    }
}

private struct AssistantInsightCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let insightId: String

    var body: some View {
        if let insight = coordinator.insightsViewModel.insights.first(where: { $0.id == insightId }) {
            InsightsCardView(insight: insight)
        }
    }
}

// MARK: - Forecast

/// "How much a day until payday": the allowance with what is free behind it, the balance day
/// by day under it, and what goes out before the date.
private struct AssistantForecastCard: View {
    let forecast: AgentReplyData.Forecast

    @Environment(\.amountsHidden) private var amountsHidden

    private static let obligationLimit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            MetricCard(
                title: String(format: String(localized: "assistant.forecast.perDay"), untilText),
                subtitle: String(
                    format: String(localized: "assistant.forecast.free"),
                    amountsHidden
                        ? Formatting.hiddenAmount(currency: forecast.currency)
                        : Formatting.formatCurrencySmart(forecast.freeAmount, currency: forecast.currency)
                ),
                value: .amount(forecast.dailyAllowance, currency: forecast.currency),
                chartPlacement: .bottom
            ) {
                Sparkline(values: forecast.balance.groups.map(\.value), markExtremes: true)
                    .accessibilityLabel(String(localized: "assistant.forecast.balance"))
            }
            if !forecast.obligations.isEmpty {
                AssistantCard(String(format: String(localized: "assistant.forecast.obligations"), untilText)) {
                    ForEach(Array(forecast.obligations.prefix(Self.obligationLimit).enumerated()), id: \.offset) { _, obligation in
                        UniversalRow(
                            label(obligation),
                            config: .info,
                            accessory: .amount(obligation.amount, currency: forecast.currency)
                        )
                    }
                }
            }
        }
    }

    private var untilText: String {
        FastDateParser.date(from: forecast.until).map { DateFormatters.day($0, includeYear: false) } ?? forecast.until
    }

    private func label(_ obligation: AgentReplyData.Forecast.Obligation) -> String {
        let day = FastDateParser.date(from: obligation.date).map { DateFormatters.day($0, includeYear: false, abbreviated: true) } ?? obligation.date
        return "\(obligation.label) · \(day)"
    }
}

// MARK: - Confirm

/// A draft to save (docs/domains/assistant.md §1, "do"): its operations as they will look in the history (a budget
/// as its new limit next to the old one, a subscription as its name, frequency and first
/// charge, a fact to remember as its text, a goal as its name and target, a debt as who and
/// how much, money towards a goal or back on a debt as the amount, an asset as its name and
/// value, a valuation as the asset and the day, a change to a saved record as what it is and
/// what it becomes, a deletion as the records that go), what Tenra guessed, Save (Delete for a
/// deletion);
/// once saved, Undo. Nothing is written before Save. Until then a tap on an income or an
/// expense opens it in the voice confirmation form (AgentDraftEditor).
private struct AssistantDraftCard: View {
    @Environment(AppCoordinator.self) private var coordinator

    let book: AgentDraftBook
    let draft: AgentDraft

    /// An operation open in the form.
    private struct Editing: Identifiable {
        let index: Int
        let operation: ParsedOperation
        var id: Int { index }
    }

    @State private var editing: Editing?
    /// Why the last edit did not apply.
    @State private var editError: String?

    var body: some View {
        let store = coordinator.transactionStore
        let state = book.states[draft.id] ?? .pending
        AssistantCard {
            if movesMany {
                // Many records to one category: how many, then each as it will be.
                InlineStatusText(
                    message: String(format: String(localized: "assistant.draft.recordsCount"), draft.operations.count),
                    type: .info
                )
                .padding(.vertical, AppSpacing.md)
            }
            ForEach(Array(draft.operations.enumerated().prefix(Self.listLimit)), id: \.offset) { index, operation in
                if case .transactionEdit(let change) = operation, movesMany {
                    transactionRow(change.after, store: store)
                } else if case .transactionEdit(let change) = operation {
                    // What is there now, then what it becomes.
                    InlineStatusText(message: String(localized: "assistant.draft.budgetWas"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                    transactionRow(change.before, store: store)
                    InlineStatusText(message: String(localized: "assistant.draft.becomes"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                    transactionRow(change.after, store: store)
                } else if case .transactionDelete(let transaction) = operation {
                    transactionRow(transaction, store: store)
                } else if Self.isTidy(operation) {
                    tidyRows(operation, store: store)
                } else if case .subscriptionState(let series, let pause) = operation {
                    recurringRow(series)
                    InlineStatusText(
                        message: pause ? String(localized: "assistant.draft.pauses") : String(localized: "assistant.draft.resumes"),
                        type: .info
                    )
                    .padding(.vertical, AppSpacing.md)
                } else if case .goalChange(let before, let after) = operation {
                    InlineStatusText(message: String(localized: "assistant.draft.budgetWas"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                    goalRow(before, store: store)
                    InlineStatusText(message: String(localized: "assistant.draft.becomes"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                    goalRow(after, store: store)
                } else if case .debtChange(let before, let after) = operation {
                    InlineStatusText(message: String(localized: "assistant.draft.budgetWas"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                    debtRow(before)
                    InlineStatusText(
                        message: after.isSettled && !before.isSettled
                            ? String(localized: "assistant.draft.debtSettles")
                            : String(localized: "assistant.draft.becomes"),
                        type: .info
                    )
                    .padding(.vertical, AppSpacing.md)
                    debtRow(after)
                } else if let preview = Self.preview(operation, id: "\(draft.id)-\(index)") {
                    let row = transactionRow(preview, store: store)
                    if case .single(let single) = operation, state == .pending || state == .failed {
                        Button {
                            editError = nil
                            editing = Editing(
                                index: index,
                                operation: AgentDraftEditor.operation(from: single, subcategories: coordinator.categoriesViewModel.subcategories)
                            )
                        } label: {
                            row
                        }
                        .buttonStyle(.bounce)
                        .accessibilityHint(String(localized: "assistant.draft.editHint"))
                        // The button keeps the row's divider inset to itself: the 44 pt icon.
                        .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
                    } else {
                        row
                    }
                } else if case .budget(let budget) = operation {
                    budgetRows(budget, store: store)
                } else if case .recurring(let recurring) = operation {
                    recurringRow(recurring.series)
                } else if case .fact(let fact) = operation {
                    factRow(fact)
                } else if case .goal(let goal) = operation {
                    goalRow(goal, store: store)
                } else if case .goalContribution(let goalId, let contribution) = operation {
                    contributionRow(goalId: goalId, contribution)
                } else if case .debt(let debt) = operation {
                    debtRow(debt)
                } else if case .debtRepayment(let debtId, let repayment) = operation {
                    repaymentRow(debtId: debtId, repayment)
                } else if case .asset(let asset) = operation {
                    assetRow(asset)
                } else if case .assetValuation(let assetId, let valuation) = operation {
                    valuationRow(assetId: assetId, valuation)
                }
            }
            if state == .pending, deletes {
                InlineStatusText(message: String(localized: "assistant.draft.deletes"), type: .warning)
                    .padding(.vertical, AppSpacing.md)
            }
            if state == .pending {
                ForEach(guesses, id: \.self) { guess in
                    InlineStatusText(message: guess, type: .warning)
                        .padding(.vertical, AppSpacing.md)
                }
                // A guess is what an edit fixes: say where.
                if !guesses.isEmpty, draft.operations.contains(where: { if case .single = $0 { true } else { false } }) {
                    InlineStatusText(message: String(localized: "assistant.draft.editTip"), type: .info)
                        .padding(.vertical, AppSpacing.md)
                }
                if let editError {
                    InlineStatusText(message: editError, type: .error)
                        .padding(.vertical, AppSpacing.md)
                }
            }
            footer(state)
        }
        .animation(AppAnimation.smooth, value: state)
        .sheet(item: $editing) { target in
            VoiceInputConfirmationView(
                transactionsViewModel: coordinator.transactionsViewModel,
                accountsViewModel: coordinator.accountsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                parsedOperation: target.operation,
                originalText: target.operation.note,
                editsDate: true,
                onUpdate: { updated in
                    Task { await apply(updated, at: target.index) }
                }
            )
            .environment(coordinator.transactionStore)
        }
    }

    /// The form's operation, resolved again, in place of the one the assistant drafted.
    private func apply(_ operation: ParsedOperation, at index: Int) async {
        let store = coordinator.transactionStore
        let result = await AgentDraftEditor.draft(
            from: operation,
            accounts: store.accounts,
            categories: store.categories,
            subcategories: coordinator.categoriesViewModel.subcategories,
            learned: .shared,
            convert: { await CurrencyConverter.convert(amount: $0, from: $1, to: $2) }
        )
        switch result {
        case .success(let edited):
            if book.replace(draft.id, at: index, with: .single(edited)) {
                editError = nil
            }
        case .failure(let issue):
            editError = AgentDraftEditor.message(for: issue)
            HapticManager.error()
        }
    }

    /// The most operations the card lists; a larger draft says how many it holds.
    private static let listLimit = 20

    /// Several edits in one draft (draft_recategorize): listed as they will be, with a count.
    private var movesMany: Bool {
        draft.operations.count > 1 && draft.operations.allSatisfy { if case .transactionEdit = $0 { true } else { false } }
    }

    /// The draft deletes records: its button says so.
    private var deletes: Bool {
        draft.operations.contains { if case .transactionDelete = $0 { true } else { false } }
    }

    /// The draft deletes an unused category: the button says "Delete", with no records to warn about.
    private var deletesCategory: Bool {
        draft.operations.contains { if case .categoryDelete = $0 { true } else { false } }
    }

    /// The draft sends words to the developer: "Send", and no Undo once sent.
    private var sendsFeedback: Bool {
        draft.operations.contains { if case .feedback = $0 { true } else { false } }
    }

    /// The draft confirms payments on review: its button says "Correct", as on that screen.
    private var confirmsReview: Bool {
        draft.operations.contains { if case .reviewConfirm = $0 { true } else { false } }
    }

    /// The draft changes what was saved before (an edit or a deletion): Undo puts it back.
    private var changesSaved: Bool {
        draft.operations.contains { operation in
            switch operation {
            case .transactionEdit, .transactionDelete, .goalChange, .debtChange, .subscriptionState, .reviewConfirm,
                 .categoryRename, .categoryMerge, .categoryDelete, .subcategoryTag, .categoryCreate, .balanceCorrection,
                 .merchantRule, .merchantBrand, .spendingReminder, .accountChange: true
            default: false
            }
        }
    }

    /// A record as its row in the history.
    private func transactionRow(_ transaction: Transaction, store: TransactionStore) -> TransactionCardView {
        TransactionCardView(
            transaction: transaction,
            currency: transaction.currency,
            styleData: CategoryStyleHelper.cached(
                category: transaction.category,
                type: transaction.type,
                customCategories: store.categories
            ),
            sourceAccount: transaction.accountId.flatMap { store.accountById[$0] },
            targetAccount: transaction.targetAccountId.flatMap { store.accountById[$0] }
        )
    }

    @ViewBuilder
    private func footer(_ state: AgentDraftState) -> some View {
        switch state {
        case .pending, .saving:
            DSButton(
                deletes || deletesCategory ? String(localized: "assistant.draft.delete")
                    : sendsFeedback ? String(localized: "assistant.draft.send")
                    : confirmsReview ? String(localized: "walletReview.confirm") : String(localized: "assistant.draft.save"),
                systemImage: deletes || deletesCategory ? "trash" : sendsFeedback ? "paperplane" : "checkmark",
                fullWidth: true,
                isLoading: state == .saving
            ) {
                Task {
                    await book.save(draft.id)
                    if case .saved? = book.states[draft.id] { HapticManager.success() } else { HapticManager.error() }
                }
            }
            .padding(.vertical, AppSpacing.md)
        case .saved where sendsFeedback:
            InlineStatusText(message: String(localized: "assistant.draft.feedbackSent"), type: .success)
                .padding(.vertical, AppSpacing.md)
        case .saved:
            HStack {
                InlineStatusText(message: deletes ? String(localized: "assistant.draft.deleted") : String(localized: "common.saved"), type: .success)
                Spacer()
                DSButton(String(localized: "assistant.draft.undo"), appearance: .flat, size: .small) {
                    Task { await book.undo(draft.id) }
                }
            }
            .padding(.vertical, AppSpacing.md)
        case .undone:
            InlineStatusText(message: changesSaved ? String(localized: "assistant.draft.restored") : String(localized: "assistant.draft.undone"), type: .info)
                .padding(.vertical, AppSpacing.md)
        case .failed:
            InlineStatusText(message: String(localized: "assistant.draft.failed"), type: .error)
                .padding(.vertical, AppSpacing.md)
            DSButton(String(localized: "assistant.draft.save"), systemImage: "arrow.clockwise", fullWidth: true) {
                Task { await book.save(draft.id) }
            }
            .padding(.vertical, AppSpacing.md)
        }
    }

    /// The new limit, and the one it replaces.
    @ViewBuilder
    private func budgetRows(_ budget: AgentBudgetDraft, store: TransactionStore) -> some View {
        let name = store.categories.first { $0.id == budget.categoryId }?.name ?? ""
        UniversalRow(
            "\(name) · \(Self.periodName(budget.period))",
            icon: "gauge.with.dots.needle.50percent",
            config: .info,
            accessory: .amount(budget.amount, currency: store.baseCurrency)
        )
        if let previous = budget.previousAmount {
            UniversalRow(
                "\(String(localized: "assistant.draft.budgetWas")) · \(Self.periodName(budget.previousPeriod))",
                config: .info,
                accessory: .amount(previous, currency: store.baseCurrency)
            )
        }
    }

    /// The rows of the drafts that tidy the data (a payment on review, a category, a
    /// subcategory, a merchant, an account's balance). Apart from `body`'s chain, which the
    /// type checker walks branch by branch: a long chain there stalls the build.
    @ViewBuilder
    private func tidyRows(_ operation: AgentDraftOperation, store: TransactionStore) -> some View {
        switch operation {
        case .reviewConfirm(let transaction):
            transactionRow(transaction, store: store)
        case .categoryRename(let before, let name):
            InlineStatusText(message: String(localized: "assistant.draft.budgetWas"), type: .info)
                .padding(.vertical, AppSpacing.md)
            categoryRow(before.name)
            InlineStatusText(message: String(localized: "assistant.draft.becomes"), type: .info)
                .padding(.vertical, AppSpacing.md)
            categoryRow(name)
        case .categoryMerge(let from, let into, let records):
            categoryRow(from.name)
            InlineStatusText(
                message: String(format: String(localized: "assistant.draft.mergesInto"), records),
                type: .info
            )
            .padding(.vertical, AppSpacing.md)
            categoryRow(into.name)
        case .categoryDelete(let category), .categoryCreate(let category):
            categoryRow(category.name)
        case .merchantRule(let merchant, let category):
            ItemRow(merchant, meta: [MetaLine([.text(category.name)])], leading: .symbol("storefront"), style: .large)
                .accessibilityElement(children: .combine)
        case .merchantBrand(let merchants, let name):
            ItemRow(
                name ?? merchants.first ?? "",
                meta: [MetaLine([.text(merchants.joined(separator: ", "))])],
                leading: .symbol("storefront"),
                style: .large
            )
            .accessibilityElement(children: .combine)
        case .feedback(let text, _):
            ItemRow(text, leading: .symbol("envelope"), style: .large)
                .accessibilityElement(children: .combine)
        case .reminder(let reminder):
            ItemRow(
                reminder.text,
                meta: [MetaLine([.text("\(DateFormatters.day(reminder.date, includeYear: false, abbreviated: true)), \(reminder.date.formatted(date: .omitted, time: .shortened))")])],
                leading: .symbol("bell"),
                style: .large
            )
            .accessibilityElement(children: .combine)
        case .spendingReminder(let state):
            ItemRow(
                String(localized: "settings.spendingReminder.title"),
                meta: [MetaLine([.text(Self.spendingReminderLine(state))])],
                leading: .symbol(state.on ? "bell.badge" : "bell.slash"),
                style: .large
            )
            .accessibilityElement(children: .combine)
        case .accountChange(let before, let after):
            InlineStatusText(message: String(localized: "assistant.draft.budgetWas"), type: .info)
                .padding(.vertical, AppSpacing.md)
            ItemRow(before.name, meta: [MetaLine([.text(Self.totalLine(before))])], leading: .symbol("creditcard"), style: .large)
            InlineStatusText(message: String(localized: "assistant.draft.becomes"), type: .info)
                .padding(.vertical, AppSpacing.md)
            ItemRow(after.name, meta: [MetaLine([.text(Self.totalLine(after))])], leading: .symbol("creditcard"), style: .large)
        case .balanceCorrection(let account, let from, let to):
            UniversalRow(
                "\(account.name) · \(String(localized: "assistant.draft.budgetWas"))",
                icon: "creditcard",
                config: .info,
                accessory: .amount(from, currency: account.currency)
            )
            UniversalRow(
                String(localized: "assistant.draft.becomes"),
                config: .info,
                accessory: .amount(to, currency: account.currency)
            )
        case .subcategoryTag(let category, let name, let transactionIds):
            categoryRow(category.name)
            InlineStatusText(
                message: String(format: String(localized: "assistant.draft.subcategory"), name, transactionIds.count),
                type: .info
            )
            .padding(.vertical, AppSpacing.md)
        default:
            EmptyView()
        }
    }

    private static func spendingReminderLine(_ state: AgentSpendingReminderState) -> String {
        guard state.on else { return String(localized: "assistant.draft.reminderOff") }
        let time = Calendar.current.date(bySettingHour: state.minutes / 60, minute: state.minutes % 60, second: 0, of: Date())
            .map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
        return String(format: String(localized: "assistant.draft.reminderOn"), time)
    }

    private static func totalLine(_ account: Account) -> String {
        account.includeInBalance ? String(localized: "assistant.draft.inTotal") : String(localized: "assistant.draft.notInTotal")
    }

    private static func isTidy(_ operation: AgentDraftOperation) -> Bool {
        switch operation {
        case .reviewConfirm, .categoryRename, .categoryMerge, .categoryDelete, .subcategoryTag, .categoryCreate, .merchantRule, .merchantBrand,
             .balanceCorrection, .feedback, .reminder, .spendingReminder, .accountChange:
            true
        default:
            false
        }
    }

    /// A category by its name.
    private func categoryRow(_ name: String) -> some View {
        ItemRow(name, leading: .symbol("square.grid.2x2"), style: .large)
    }

    /// The subscription or regular payment: its name, how often, the first charge, the amount.
    private func recurringRow(_ series: RecurringSeries) -> some View {
        let first = FastDateParser.date(from: series.startDate).map { DateFormatters.day($0, includeYear: false, abbreviated: true) } ?? series.startDate
        return UniversalRow(
            "\(series.description) · \(series.frequency.displayName) · \(first)",
            icon: series.kind == .subscription ? "repeat.circle" : "repeat",
            config: .info,
            accessory: .amount(NSDecimalNumber(decimal: series.amount).doubleValue, currency: series.currency)
        )
    }

    /// A fact to remember: its text, and what it replaces or that it goes.
    private func factRow(_ fact: AgentFactDraft) -> some View {
        let note: String
        if fact.text == nil {
            note = String(localized: "assistant.fact.forget")
        } else if let before = fact.replaces {
            note = String(format: String(localized: "assistant.fact.was"), before.text)
        } else {
            note = String(localized: "assistant.fact.remember")
        }
        return ItemRow(
            fact.text ?? fact.replaces?.text ?? "",
            meta: [MetaLine([.text(note)])],
            leading: .symbol(fact.text == nil ? "eraser" : "brain"),
            // A row of the card's section: it pads itself 12 pt (AssistantCard, DesignKit 8.6.0).
            style: .large
        )
        .accessibilityElement(children: .combine)
    }

    /// A new goal: its name, the deadline and the account it follows, the target.
    private func goalRow(_ goal: SavingsGoal, store: TransactionStore) -> some View {
        var parts = [goal.name]
        if let deadline = goal.deadline { parts.append(DateFormatters.displayDateOmittingCurrentYear(deadline)) }
        if let accountId = goal.linkedAccountId, let account = store.accountById[accountId] { parts.append(account.name) }
        return UniversalRow(
            parts.joined(separator: " · "),
            icon: "target",
            config: .info,
            accessory: .amount(goal.targetAmount, currency: goal.currency)
        )
    }

    /// Money towards a goal: the goal and the day, the amount.
    private func contributionRow(goalId: String, _ contribution: GoalContribution) -> some View {
        let goal = coordinator.goalStore.goal(id: goalId)
        let day = DateFormatters.displayDateOmittingCurrentYear(contribution.date)
        return UniversalRow(
            "\(goal?.name ?? "") · \(day)",
            icon: "plus.circle",
            config: .info,
            accessory: .amount(contribution.amount, currency: goal?.currency ?? "")
        )
    }

    /// A new debt: who, which way and by when, the amount.
    private func debtRow(_ debt: PersonalDebt) -> some View {
        var parts = [
            debt.person,
            debt.direction == .owedToMe ? String(localized: "debt.section.owedToMe") : String(localized: "debt.section.iOwe"),
        ]
        if let due = debt.dueDate { parts.append(DateFormatters.displayDateOmittingCurrentYear(due)) }
        return UniversalRow(
            parts.joined(separator: " · "),
            icon: debt.direction == .owedToMe ? "arrow.down.left.circle" : "arrow.up.right.circle",
            config: .info,
            accessory: .amount(debt.amount, currency: debt.currency)
        )
    }

    /// Money back on a debt: who and the day, the amount.
    private func repaymentRow(debtId: String, _ repayment: DebtRepayment) -> some View {
        let debt = coordinator.debtStore.debt(id: debtId)
        let day = DateFormatters.displayDateOmittingCurrentYear(repayment.date)
        return UniversalRow(
            "\(debt?.person ?? "") · \(day)",
            icon: "arrow.uturn.down",
            config: .info,
            accessory: .amount(repayment.amount, currency: debt?.currency ?? "")
        )
    }

    /// A new asset: its name and kind, what it is worth (or what it cost).
    private func assetRow(_ asset: Asset) -> some View {
        let summary = AssetValuationMath.summary(of: asset)
        return UniversalRow(
            "\(asset.name) · \(AssetEditView.title(of: asset.kind))",
            icon: Self.symbol(of: asset.kind),
            config: .info,
            accessory: .amount(summary.value, currency: asset.currency)
        )
    }

    /// A valuation: the asset and the day, the value.
    private func valuationRow(assetId: String, _ valuation: AssetValuation) -> some View {
        let asset = coordinator.assetStore.asset(id: assetId)
        let day = DateFormatters.displayDateOmittingCurrentYear(valuation.date)
        return UniversalRow(
            "\(asset?.name ?? "") · \(day)",
            icon: "chart.line.uptrend.xyaxis",
            config: .info,
            accessory: .amount(valuation.value, currency: asset?.currency ?? "")
        )
    }

    /// The kind's own symbol, for a row that takes a symbol's name.
    private static func symbol(of kind: AssetKind) -> String {
        if case .sfSymbol(let name) = kind.defaultIcon { return name }
        return "shippingbox"
    }

    private static func periodName(_ period: CustomCategory.BudgetPeriod) -> String {
        switch period {
        case .weekly: String(localized: "budget.weekly")
        case .monthly: String(localized: "budget.monthly")
        case .yearly: String(localized: "yearly")
        }
    }

    /// What Tenra filled in itself, for the person to check before saving.
    private var guesses: [String] {
        let warnings = draft.operations.flatMap { operation -> [DraftWarning] in
            if case .single(let single) = operation { return single.warnings }
            return []
        }
        let recurringGuessed = draft.operations.contains { operation in
            if case .recurring(let recurring) = operation { return recurring.accountGuessed }
            if case .transfer(let transfer) = operation { return transfer.sourceGuessed }
            return false
        }
        var lines: [String] = []
        if warnings.contains(.accountInferred) || recurringGuessed {
            lines.append(String(localized: "assistant.draft.accountGuessed"))
        }
        if warnings.contains(where: { if case .categorySubstituted = $0 { true } else { false } }) {
            lines.append(String(localized: "assistant.draft.categoryGuessed"))
        }
        return lines
    }

    /// The operation as the transaction it will become, for the row; nil for a budget, a
    /// recurring payment, a fact, a goal or a debt, which have rows of their own.
    private static func preview(_ operation: AgentDraftOperation, id: String) -> Transaction? {
        switch operation {
        case .budget, .recurring, .fact, .goal, .goalContribution, .debt, .debtRepayment, .asset, .assetValuation,
             .transactionEdit, .transactionDelete, .goalChange, .debtChange, .subscriptionState, .reviewConfirm,
             .categoryRename, .categoryMerge, .categoryDelete, .subcategoryTag, .categoryCreate, .balanceCorrection,
             .merchantRule, .merchantBrand, .feedback, .reminder, .spendingReminder, .accountChange:
            return nil
        case .single(let draft):
            return Transaction(
                id: id,
                date: FastDateParser.string(from: draft.date),
                description: draft.note,
                amount: draft.amount,
                currency: draft.currency,
                convertedAmount: draft.convertedAmount,
                type: draft.type,
                category: draft.categoryName,
                accountId: draft.accountId
            )
        case .transfer(let transfer):
            return Transaction(
                id: id,
                date: FastDateParser.string(from: transfer.date),
                description: transfer.note,
                amount: transfer.amount,
                currency: transfer.currency,
                convertedAmount: transfer.conversion.convertedAmount,
                type: .internalTransfer,
                category: TransactionType.transferCategoryName,
                accountId: transfer.fromAccountId,
                targetAccountId: transfer.toAccountId,
                targetCurrency: transfer.conversion.targetCurrency,
                targetAmount: transfer.conversion.targetAmount
            )
        }
    }
}

// MARK: - Open

/// A row into one of the app's screens, pushed on the assistant's stack: a standard row in a
/// card that pads it at the sides (DesignKit 8.0.0), in the accent, with the chevron of a push
/// outside a List.
/// A page out of the app from an `open` block: Tenra's "Write a Review" page in the App Store
/// ("app_review"), the Apple Account's subscriptions ("manage_subscription").
private struct AssistantReviewLink: View {
    let label: String
    let url: URL
    let systemImage: String

    static let url = RatingPromptService.writeReviewURL
    static let subscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!

    var body: some View {
        Link(destination: url) {
            UniversalRow(
                config: .standard,
                leadingIcon: .sfSymbol(systemImage, color: AppColors.accent, size: AppIconSize.lg),
                title: label,
                titleColor: AppColors.accent
            ) {
                DisclosureChevron()
            }
            .padding(.horizontal, AppSpacing.lg)
            .contentShape(Rectangle())
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}

private struct AssistantOpenLink: View {
    let route: AssistantRoute
    let label: String

    var body: some View {
        NavigationLink(value: route) {
            UniversalRow(
                config: .standard,
                leadingIcon: .sfSymbol(route.systemImage, color: AppColors.accent, size: AppIconSize.lg),
                title: label,
                titleColor: AppColors.accent
            ) {
                DisclosureChevron()
            }
            .padding(.horizontal, AppSpacing.lg)
            .contentShape(Rectangle())
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}
