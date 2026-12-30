//
//  InsightModels.swift
//  Tenra
//
//  Phase 17: Financial Insights Feature
//  Data models for smart financial insights and analytics
//

import SwiftUI

// MARK: - Core Insight Model

/// Represents a single actionable financial insight
struct Insight: Identifiable, Hashable {
    let id: String
    let type: InsightType
    let title: String
    let subtitle: String
    let metric: InsightMetric
    let trend: InsightTrend?
    let severity: InsightSeverity
    let category: InsightCategory
    let detailData: InsightDetailData?
    /// Purpose-built mini-visual for the feed card (2026-07 visual refresh). When set,
    /// InsightsCardView renders it instead of deriving a chart from `detailData`; `nil`
    /// falls back to the legacy detailData-driven mini-chart. Defaulted so the dozens of
    /// existing construction sites stay valid.
    var cardVisual: InsightCardVisual? = nil
    /// Push identity of an EVENT signal (a one-off happening, e.g. a subscription price
    /// increase: series + new amount). When set, `InsightSignalService` pushes the
    /// insight once per key instead of once per 7 days per `id` (the rule for STATE
    /// signals such as a budget that stays overspent). Not part of `==`: never rendered.
    var signalKey: String? = nil
    /// The subtitle with its amount drawn as "••••" (`Formatting.hiddenAmount`), for an
    /// insight whose subtitle carries an amount (the savings rate's saved money). Shown
    /// through `subtitle(amountsHidden:)` while the person hides amounts.
    var hiddenSubtitle: String? = nil

    /// What the insight is about, for the card with actions on Analytics (AttentionItem): the
    /// category, the series or the merchant, and what it is compared with.
    var subject: InsightSubject? = nil

    /// The subtitle to show: the hidden variant while amounts are hidden, when there is one.
    func subtitle(amountsHidden: Bool) -> String {
        amountsHidden ? (hiddenSubtitle ?? subtitle) : subtitle
    }

    // Hash by id only (detailData holds non-Hashable Colors). Equality is VALUE-BASED on the
    // display-affecting fields, though — insight ids are stable across granularities
    // (e.g. "top_spending_Дом" when "Дом" tops every period), so id-only equality made
    // SwiftUI treat a new granularity's card as unchanged and skip re-rendering, leaving stale
    // numbers. Comparing the rendered fields lets SwiftUI detect the change. (Hashable contract
    // holds: equal values share an id, hence the same hash.)
    static func == (lhs: Insight, rhs: Insight) -> Bool {
        lhs.id == rhs.id &&
        lhs.type == rhs.type &&
        lhs.title == rhs.title &&
        lhs.subtitle == rhs.subtitle &&
        lhs.hiddenSubtitle == rhs.hiddenSubtitle &&
        lhs.metric == rhs.metric &&
        lhs.trend == rhs.trend &&
        lhs.severity == rhs.severity &&
        lhs.category == rhs.category &&
        lhs.cardVisual == rhs.cardVisual &&
        lhs.subject == rhs.subject
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// What an insight is about (`Insight.subject`).
nonisolated struct InsightSubject: Hashable, Sendable {
    /// A category's key (`InsightsService.categoryKey`), a series' id or a merchant's key.
    let key: String
    /// The figure it is compared with, in the metric's currency: last month by the same day, the
    /// old price, the earlier average check.
    let before: Double
    /// What the change costs in a year, for a price.
    var perYear: Double? = nil
}

// MARK: - Card Visual (2026-07 visual refresh)

/// Purpose-built mini-visual for an insight's feed card, rendered in the trailing
/// 120×60pt slot. Generators set ready-to-draw values; deliberately decoupled from
/// `InsightDetailData` (the detail-screen contract, which stays untouched).
///
/// Visual grammar (docs/domains/charts.md §Insight mini-visuals): solid fill = fact,
/// translucent/dashed = forecast, gray = comparison base, tick = norm/target marker.
enum InsightCardVisual: Equatable {
    /// Two-bar was/now comparison: muted gray `previous`, `color`-tinted `current`.
    /// `isProjection` renders the current bar translucent with a dashed outline.
    case barPair(previous: Double, current: Double, color: Color, isProjection: Bool)
    /// Half-circle gauge: `value` against a `norm` tick on a relative scale
    /// (scale = max(value × 1.15, norm × 2), so the norm tick never hugs an edge).
    case halfGauge(value: Double, norm: Double, color: Color)
    /// Budget-consumption ring (ProgressRing reuse), `progress` 0…1+.
    case ring(progress: Double, isOverBudget: Bool)
    /// Composition donut (MiniDonut reuse).
    case donut([DonutSlice])
    /// Up to 3 thin per-category budget bars (LinearProgressBar reuse) — a
    /// "N categories over budget" card must show N offenders, not just the worst.
    case budgetBars([CardBudgetBar])
    /// Segmented milestone scale (emergency fund): `value` filled out of
    /// `maxValue` segments, target tick at `target`.
    case milestoneGauge(value: Double, target: Double, maxValue: Double, color: Color)
    /// Sparkline with extras the plain detailData fallback can't express:
    /// a dashed projection tail to `projectedValue` (hollow endpoint), and/or
    /// min/max extreme markers (period records). Generators pass the points
    /// they want shown (already sliced/cumulative) — no card-side slicing.
    case sparkline(points: [PeriodDataPoint], series: PeriodChartSeries, projectedValue: Double?, markExtremes: Bool)
    /// Horizontal stacked composition bar (MiniProportionBar) — e.g. the
    /// recurring total split into top subscriptions + "other".
    case proportionBar([DonutSlice])
    /// A row of small bars, one in colour (DesignKit's MiniBars): "By day"'s seven weekdays
    /// in the calendar's order, the busiest highlighted, their initials under them.
    case weekdayBars(values: [Double], highlighted: Int, labels: [String])
}

/// One row of the `.budgetBars` card visual.
struct CardBudgetBar: Equatable {
    let id: String
    /// Raw budget consumption, 0–100+.
    let percentage: Double
    let isOverBudget: Bool
    /// End-of-period projection (0–100+). When set, LinearProgressBar renders the
    /// span from `percentage` to it as a translucent forecast segment with the
    /// 100% limit tick visible.
    let projectedPercentage: Double?
    let color: Color
}

// MARK: - Insight Type

enum InsightType: String, Hashable {
    case topSpendingCategory
    case spendingSpike
    case monthOverMonthChange
    case averageDailySpending
    case incomeGrowth
    case incomeSourceBreakdown
    case budgetOverspend
    case budgetUnderutilized
    case projectedOverspend
    case categoryTrend
    case subcategoryBreakdown
    case totalRecurringCost
    case subscriptionGrowth
    case netCashFlow
    case bestMonth       // merged "period records" card (best + worst rankings in detail)
    case projectedBalance
    case accountActivity
    case totalWealth      // Current sum of all account balances
    case wealthGrowth     // Monthly/period growth of accumulated balance
    case savingsRate       // (income - expenses) / income %
    case emergencyFund     // months of expenses covered by balance
    case spendingForecast  // projected 30-day spend
    case yearOverYear      // this month vs same month last year
    case accountDormancy        // accounts idle 30+ days with non-zero balance
    case subscriptionPriceIncrease // latest charge higher than the previous one (audit 2026-07)
    case largeTransaction          // big non-recurring expense vs 90d average (audit 2026-07)
    case spendingByDay             // "By day": the weekdays of everyday spending, their categories, patterns
    case topMerchant               // where the current bucket's money went, by merchant
    case averageCheckGrowth        // a merchant's average check, 90 days against the 90 before
    case dailyAllowance            // "For today": a day's money until the next income (DailyAllowance)
    case netWorth                  // money + assets + owed to me − loans − I owe (NetWorthCalculator)
}

// MARK: - Insight Metric

struct InsightMetric: Hashable {
    let value: Double
    let formattedValue: String
    let currency: String?
    let unit: String?
}

// MARK: - Insight Trend

struct InsightTrend: Hashable {
    let direction: TrendDirection
    let changePercent: Double?
    let changeAbsolute: Double?
    let comparisonPeriod: String
    /// The comparison with its amount drawn as "••••", when it carries one ("was 2 990 ₸").
    var hiddenComparisonPeriod: String? = nil

    /// The comparison to show: the hidden variant while amounts are hidden, when there is one.
    func comparisonPeriod(amountsHidden: Bool) -> String {
        amountsHidden ? (hiddenComparisonPeriod ?? comparisonPeriod) : comparisonPeriod
    }

    var trendColor: Color {
        switch direction {
        case .up: return Color.income
        case .down: return AppColors.Status.negative
        case .flat: return AppColors.Text.secondary
        }
    }

    var trendIcon: String {
        switch direction {
        case .up: return "arrow.up.right"
        case .down: return "arrow.down.right"
        case .flat: return "arrow.right"
        }
    }
}

nonisolated enum TrendDirection: Hashable {
    case up, down, flat
}

// MARK: - Trend Direction Semantics

extension InsightType {
    /// Whether an upward trend is *bad* for the user (e.g., expenses growing,
    /// budget overshoot increasing). Used to colour the trend badge contextually:
    /// when `true`, `.up` renders red and `.down` renders green — inverting the
    /// default which assumes growth is good.
    var upIsBadForUser: Bool {
        switch self {
        case .spendingSpike, .monthOverMonthChange, .averageDailySpending,
             .categoryTrend, .totalRecurringCost, .subscriptionGrowth,
             .budgetOverspend, .budgetUnderutilized, .projectedOverspend, .accountDormancy,
             .yearOverYear, .spendingForecast, .subscriptionPriceIncrease, .largeTransaction,
             .averageCheckGrowth, .spendingByDay:
            return true
        case .topSpendingCategory, .topMerchant, .incomeGrowth, .incomeSourceBreakdown,
             .netCashFlow, .bestMonth, .projectedBalance, .accountActivity,
             .totalWealth, .wealthGrowth, .savingsRate, .emergencyFund,
             .subcategoryBreakdown, .dailyAllowance, .netWorth:
            return false
        }
    }
}

extension Insight {
    /// Colour override for the trend badge — applied when `type.upIsBadForUser`
    /// flips the default semantics. Returns `nil` when default colouring
    /// (trend.direction → income/destructive) is correct.
    var trendBadgeColorOverride: Color? {
        guard let trend, type.upIsBadForUser else { return nil }
        switch trend.direction {
        case .up:   return AppColors.Status.negative
        case .down: return AppColors.Status.positive
        case .flat: return AppColors.Text.secondary
        }
    }
}

// MARK: - Insight Severity

nonisolated enum InsightSeverity: String, Hashable {
    case positive
    case neutral
    case warning
    case critical

    var color: Color {
        switch self {
        case .positive: return AppColors.Status.positive
        case .neutral: return AppColors.accent
        case .warning: return AppColors.Status.warning
        case .critical: return AppColors.Status.negative
        }
    }

    var icon: String {
        switch self {
        case .positive: return "checkmark.circle.fill"
        case .neutral: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }

    var sortOrder: Int {
        switch self {
        case .critical: return 0
        case .warning:  return 1
        case .neutral:  return 2
        case .positive: return 3
        }
    }
}

// MARK: - Insight Category

enum InsightCategory: String, CaseIterable, Hashable {
    case spending
    case income
    case budget
    case recurring
    case cashFlow
    case wealth      // Accumulated capital card
    case savings
    case forecasting

    var displayName: String {
        switch self {
        case .spending:    return String(localized: "insights.spending")
        case .income:      return String(localized: "insights.income")
        case .budget:      return String(localized: "insights.budget")
        case .recurring:   return String(localized: "insights.recurring")
        case .cashFlow:    return String(localized: "insights.cashFlow")
        case .wealth:      return String(localized: "insights.wealth")
        case .savings:     return String(localized: "insights.savings")
        case .forecasting: return String(localized: "insights.forecasting")
        }
    }

    var icon: String {
        switch self {
        case .spending:    return "arrow.down.circle"
        case .income:      return "arrow.up.circle"
        case .budget:      return "gauge.with.dots.needle.33percent"
        case .recurring:   return "repeat.circle"
        case .cashFlow:    return "chart.line.uptrend.xyaxis"
        case .wealth:      return "banknote"
        case .savings:     return "banknote.fill"
        case .forecasting: return "chart.line.uptrend.xyaxis.circle"
        }
    }
}

// MARK: - Detail Data

enum InsightDetailData: Hashable {
    case categoryBreakdown([CategoryBreakdownItem])
    case categoryBreakdownPaged(CategoryBreakdownPages)  // One breakdown per period, swipeable
    case periodTrend([PeriodDataPoint])         // Granularity-aware trend
    case budgetProgressList([BudgetInsightItem])
    case recurringList([RecurringInsightItem])
    case accountComparison([AccountInsightItem])
    case wealthBreakdown([AccountInsightItem])   // Per-account balances
    case formulaBreakdown(InsightFormulaModel)   // Header + hero + formula rows + recommendation
    case dailyAllowance(DailyAllowanceDetail)   // "For today": the formula, then each payment set aside
    case weekdayPattern(WeekdayPatternDetail)   // "By day": heatmap, weekdays, their categories, patterns
    case netWorth(NetWorthDetail)               // Net worth: its chart over the granularity, then the formula
}

// MARK: - Net worth

/// Net worth's detail (`net_worth`, InsightsService+Wealth): the formula of its parts today and
/// net worth at the end of each period of the granularity, in `cumulativeBalance` (the wealth
/// chart's series), for the chart above it.
struct NetWorthDetail: Hashable {
    let formula: InsightFormulaModel
    let points: [PeriodDataPoint]
}

// MARK: - By day

/// "By day"'s detail (`spending_by_day`): the days of the window for the heatmap, each
/// weekday's average and its categories, and what stands out. Everyday spending only
/// (InsightsService+Spending, `generateSpendingByDay`).
struct WeekdayPatternDetail: Hashable {
    /// Each day's everyday spending, keyed by the day's start: the heatmap's squares.
    let days: [Date: Double]
    /// Weeks the heatmap shows: the window.
    let weeks: Int
    /// The seven weekdays in the calendar's order (Monday first where weeks start on Monday).
    let weekdays: [WeekdaySpending]
    /// Index in `weekdays` of the busiest.
    let busiestIndex: Int
    /// What stands out: weekends or weekdays, a part of the month, a category on a weekday.
    let patterns: [WeekdayPatternItem]
}

/// One weekday of "By day".
struct WeekdaySpending: Identifiable, Hashable {
    /// `Calendar` weekday: 1 is Sunday.
    let id: Int
    /// "Saturday" (capitalized), for the chart's banner.
    let name: String
    /// "Sat", for the chart's axis.
    let shortName: String
    /// "on Saturdays", to go inside a sentence (`insights.byDay.on.<id>`).
    let onPhrase: String
    /// Its total ÷ how many of it the window had.
    let average: Double
    /// Its categories, largest first: amounts are averages per this weekday, percentages its
    /// shares of the weekday's total.
    let categories: [CategoryBreakdownItem]
}

/// A line of "What stands out": an average per day, said against what it is compared with.
struct WeekdayPatternItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let amount: Double
    let icon: IconSource?
    let tint: Color

    // Color is not Hashable; hash and compare by id only.
    static func == (lhs: WeekdayPatternItem, rhs: WeekdayPatternItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - For today

/// "For today"'s detail, built on the main actor by UntilPaydayCard (the off-main insights
/// generator has no forecast): how the figure is reached, each payment set aside, and the
/// currencies whose payments could not be converted.
struct DailyAllowanceDetail: Hashable {
    let formula: InsightFormulaModel
    let payments: [AllowancePaymentItem]
    let missingRates: [String]
}

/// A payment "For today" sets aside, in the base currency.
struct AllowancePaymentItem: Identifiable, Hashable {
    let id: String
    let label: String
    let date: Date
    let amount: Double
    /// A logo (a subscription's, a bank's) drawn as it is when `tint` is nil; else a symbol on
    /// the tint, the category's colour, as in History.
    let icon: IconSource?
    let tint: Color?

    // Color is not Hashable; hash and compare by id only.
    static func == (lhs: AllowancePaymentItem, rhs: AllowancePaymentItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Paged Category Breakdown

/// A category breakdown for a single period (week / month / quarter / year).
/// `items` is empty when the period had no realized activity — the detail view
/// renders an empty state for that page so the user can keep swiping.
///
/// Flavor-neutral: used for both expense categories (`topSpendingCategory`) and
/// income sources (`incomeSourceBreakdown`), so `total` is the period's realized
/// expense OR income total depending on which generator built it.
struct PeriodCategoryBreakdown: Identifiable, Hashable {
    let id: String           // period grouping key (e.g. "2026-06")
    let label: String        // human-readable period label (e.g. "June 2026")
    let total: Double
    let items: [CategoryBreakdownItem]
}

/// Ordered (chronological) per-period category breakdowns plus the index of the
/// current period, so the detail pager opens on "today" and swipes back to the
/// first transaction's period.
struct CategoryBreakdownPages: Hashable {
    let periods: [PeriodCategoryBreakdown]
    let currentIndex: Int
}

// MARK: - Category Breakdown

struct CategoryBreakdownItem: Identifiable, Hashable {
    let id: String
    let categoryName: String
    let amount: Double
    let percentage: Double
    let color: Color
    let iconSource: IconSource?
    let subcategories: [SubcategoryBreakdownItem]

    // Color is not Hashable; hash and compare by id only (consistent Hashable contract).
    static func == (lhs: CategoryBreakdownItem, rhs: CategoryBreakdownItem) -> Bool {
        lhs.id == rhs.id
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct SubcategoryBreakdownItem: Identifiable, Hashable {
    let id: String
    let name: String
    let amount: Double
    let percentage: Double
    /// Icon of the entity behind the row, when the row IS an entity rather than a
    /// subcategory name: loan / deposit accounts in the synthetic-category deep dives
    /// (`InsightsService.DeepDiveGrouping`). `id` is then the account id, so the view
    /// layer fills this in from the store — the nonisolated generator has no access to
    /// account icons. `nil` for plain subcategory rows.
    var iconSource: IconSource? = nil
}

// MARK: - Category Deep Dive (paged)

/// One row of a category drill-down period: a subcategory, or the loan / deposit account
/// behind a synthetic category (`InsightsService.DeepDiveGrouping`, `id` = account id).
/// Sendable: built off the main actor by `InsightsService.categoryDeepDivePeriods`.
nonisolated struct CategoryDeepDiveRow: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let amount: Double
    /// Share of the period total, 0–100.
    let percentage: Double
}

/// A category's drill-down for one period at the selected granularity: its realized
/// total, the breakdown rows and the previous period's total for the comparison card.
nonisolated struct CategoryDeepDivePeriod: Identifiable, Equatable, Sendable {
    /// Period grouping key ("2026-05", "2026-W19", "2026-Q2", "2026", "all").
    let id: String
    /// Heading label of the period (`InsightGranularity.headingLabel(for:)`).
    let label: String
    /// The category's realized total in the period, in base currency.
    let total: Double
    /// Largest first; empty when the category had no activity in the period.
    let rows: [CategoryDeepDiveRow]
    /// Heading label of the period before this one; `nil` when the granularity has
    /// none (`.allTime`), which hides the comparison card.
    let previousLabel: String?
    /// The category's realized total in the previous period (0 when there is none).
    let previousTotal: Double
}

/// A drill-down page ready to render: the period's figures plus its rows as breakdown
/// items, with the account logos attached on the main actor (the off-main builder can't
/// read them).
struct CategoryDeepDivePage: Identifiable {
    let period: CategoryDeepDivePeriod
    let items: [SubcategoryBreakdownItem]

    var id: String { period.id }
}

// MARK: - Budget Insight Item

struct BudgetInsightItem: Identifiable, Hashable {
    let id: String
    let categoryName: String
    let budgetAmount: Double
    let spent: Double
    let percentage: Double
    let isOverBudget: Bool
    let color: Color
    let daysRemaining: Int
    let projectedSpend: Double
    let iconSource: IconSource?

    // Color is not Hashable; hash and compare by id only (consistent Hashable contract).
    static func == (lhs: BudgetInsightItem, rhs: BudgetInsightItem) -> Bool {
        lhs.id == rhs.id
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Recurring Insight Item

struct RecurringInsightItem: Identifiable, Hashable {
    let id: String
    let name: String
    let amount: Decimal
    let currency: String
    let frequency: RecurringFrequency
    let kind: RecurringSeriesKind
    let status: SubscriptionStatus?
    let iconSource: IconSource?
    let monthlyEquivalent: Double
}

// MARK: - Account Insight Item

struct AccountInsightItem: Identifiable, Hashable {
    let id: String
    let accountName: String
    let currency: String
    let balance: Double
    let transactionCount: Int
    let lastActivityDate: Date?
    let iconSource: IconSource?
}

// MARK: - Financial Health Score (Phase 24)

/// A composite 0-100 score summarising the user's financial wellness.
struct FinancialHealthScore {
    let score: Int           // 0-100
    let grade: String        // "Excellent" / "Good" / "Fair" / "Needs Attention"
    let gradeColor: Color

    let savingsRateScore:      Int    // 0-100, weight 0.30
    let budgetAdherenceScore:  Int    // 0-100, weight 0.25
    let recurringRatioScore:   Int    // 0-100, weight 0.20
    let emergencyFundScore:    Int    // 0-100, weight 0.15
    let cashflowScore:         Int    // 0-100, weight 0.10

    // MARK: Raw values (for the detail screen)

    let savingsRatePercent:      Double  // e.g. 12.4
    let budgetsOnTrack:          Int     // e.g. 7
    let budgetsTotal:            Int     // 0 = budget component excluded
    let recurringMonthlyTotal:   Double  // baseCurrency, monthly equivalent
    let recurringPercentOfIncome: Double // e.g. 38.5
    let monthsCovered:           Double  // e.g. 1.8
    let avgMonthlyExpenses:      Double  // baseCurrency
    let avgMonthlyNetFlow:       Double  // baseCurrency, signed
    let totalBalance:            Double  // baseCurrency
    let netFlowPercent:          Double  // e.g. -7.2
    let totalIncomeWindow:       Double  // baseCurrency
    let totalExpensesWindow:     Double  // baseCurrency
    let baseCurrency:            String
    let isBudgetComponentActive: Bool    // mirrors budgetsTotal > 0
    let monthsInWindow:          Int     // # of monthly aggregates the score is built from

    /// The score at the end of last month (`computePreviousHealthScore`), for the trend on the
    /// health hero; nil when there is no earlier month to compare with.
    var previousScore:           Int?    = nil
}

extension FinancialHealthScore {
    /// Computed from real income: a placeholder (`unavailable()`) is not a score of 0 and is
    /// not shown as one.
    nonisolated var isAvailable: Bool {
        totalIncomeWindow > 0
    }

    /// Returns a placeholder when there is not enough data to compute a score.
    nonisolated static func unavailable() -> FinancialHealthScore {
        FinancialHealthScore(
            score: 0,
            grade: String(localized: "insights.healthGrade.needsAttention"),
            gradeColor: AppColors.Status.negative,
            savingsRateScore: 0,
            budgetAdherenceScore: 0,
            recurringRatioScore: 0,
            emergencyFundScore: 0,
            cashflowScore: 0,
            savingsRatePercent: 0,
            budgetsOnTrack: 0,
            budgetsTotal: 0,
            recurringMonthlyTotal: 0,
            recurringPercentOfIncome: 0,
            monthsCovered: 0,
            avgMonthlyExpenses: 0,
            avgMonthlyNetFlow: 0,
            totalBalance: 0,
            netFlowPercent: 0,
            totalIncomeWindow: 0,
            totalExpensesWindow: 0,
            baseCurrency: "",
            isBudgetComponentActive: false,
            monthsInWindow: 0
        )
    }
}
