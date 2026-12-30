//
//  PeriodOverviewSection.swift
//  Tenra
//
//  How the period goes, at the top of Analytics: its expenses, income or the difference, against the
//  same day of the period before, and the two of them day by day in one chart, with a dotted way to
//  the month's projected end (PeriodOverview). Hold a finger on the chart to read a day. All time
//  has no period before it: its months stand as bars. The amount opens the periods one by one.
//

import SwiftUI

struct PeriodOverviewSection: View {
    let overview: PeriodOverview?
    /// The totals shown while there is no overview (all time).
    let totals: PeriodOverview.Totals
    /// All time's months.
    let months: [PeriodDataPoint]
    let currency: String
    /// Ready questions to Ten; nil where it cannot run.
    let onAsk: ((String) -> Void)?

    @Environment(\.amountsHidden) private var amountsHidden
    @State private var side = PeriodOverview.Side.expenses
    /// The day under the finger.
    @State private var selection: Double?

    private var reading: PeriodOverview.Reading? {
        guard let selection, let overview else { return nil }
        return overview.reading(day: Int(selection.rounded()), side: side)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            SegmentedPicker(
                title: String(localized: "analytics.side"),
                selection: $side,
                options: PeriodOverview.Side.allCases.map { (label: $0.title, value: $0) }
            )
            figure
            if let overview {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    chart(overview)
                    legend(overview)
                }
            }
        }
        .screenPadding()
        if let onAsk, overview?.isComparable == true {
            // To the screen's edges, as it scrolls.
            SuggestionChips(questions, systemImage: "sparkles", inset: AppSpacing.lg, action: onAsk)
        }
        if overview == nil, months.count >= 2 {
            // Bars bleed to the screen's edges: they scroll.
            ChartSwitcher(
                dataPoints: months, series: side.chartSeries, granularity: .month, currency: currency, initialStyle: .bar
            )
        }
    }

    // MARK: - The figure

    private var figure: some View {
        NavigationLink(value: InsightsPage.summary(side.focus)) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                HStack(spacing: AppSpacing.xs) {
                    FormattedAmountText(
                        amount: reading.map { $0.value ?? $0.previous ?? 0 } ?? side.value(overview?.now ?? totals),
                        currency: currency,
                        fontSize: AppTypography.h1,
                        fontWeight: .bold,
                        color: AppColors.Text.primary
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    if reading == nil { DisclosureChevron() }
                }
                caption
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("insights.overview")
    }

    @ViewBuilder
    private var caption: some View {
        if let overview {
            if let reading {
                Text(caption(of: reading, in: overview))
            } else if let before = overview.previousToday {
                comparison(side.value(overview.now), before: side.value(before), overview: overview)
            } else {
                Text(String(localized: "analytics.compare.later"))
            }
        } else {
            Text(String(localized: "insights.granularity.allTime"))
        }
    }

    /// "28 400 ₸ less than by 16 November", in green or red by which way is better.
    private func comparison(_ now: Double, before: Double, overview: PeriodOverview) -> some View {
        let change = now - before
        let isSame = abs(change) < max(1, abs(before) * 0.005)
        let day = sameDay(as: overview.today, in: overview)
        let key: String.LocalizationValue = change > 0 ? "analytics.compare.more" : "analytics.compare.less"
        let isGood = (change > 0) == side.moreIsGood
        return HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            if !isSame {
                Image(symbol: change > 0 ? "arrow.up.right" : "arrow.down.right")
                    .accessibilityHidden(true)
            }
            Text(isSame
                ? String(format: String(localized: "analytics.compare.same"), day)
                : String(format: String(localized: key), money(abs(change)), day))
        }
        .foregroundStyle(isSame ? AppColors.Text.secondary : isGood ? AppColors.Status.positiveText : AppColors.Status.negativeText)
    }

    /// "By 12 December, last time 45 000 ₸".
    private func caption(of reading: PeriodOverview.Reading, in overview: PeriodOverview) -> String {
        let day = DateFormatters.day(overview.date(ofDay: reading.day), includeYear: false)
        let isForecast = reading.isProjected && reading.value != nil
        let when = String(format: String(localized: isForecast ? "analytics.reading.projected" : "analytics.reading.day"), day)
        guard let previous = reading.previous else { return when }
        guard reading.value != nil else {
            // Past the last known day without a forecast: the figure is the period before's.
            return String(format: String(localized: "analytics.reading.day"), sameDay(as: reading.day, in: overview))
        }
        return String(
            format: String(localized: "insights.pairFormat"),
            when,
            String(format: String(localized: "analytics.reading.before"), money(previous))
        )
    }

    /// The day of the period before that a day of this one is compared with.
    private func sameDay(as number: Int, in overview: PeriodOverview) -> String {
        let day = overview.date(ofDay: number)
        let end = overview.granularity.previousPeriodToDate(now: day)?.end ?? day
        let last = AppCalendar.current.date(byAdding: .day, value: -1, to: end) ?? end
        return DateFormatters.day(last, includeYear: false)
    }

    // MARK: - The chart

    private func chart(_ overview: PeriodOverview) -> some View {
        let points = overview.current.enumerated().map { OverlayLineChart.Point(x: Double($0.offset + 1), y: side.value($0.element)) }
        let before = overview.previous.enumerated().map { OverlayLineChart.Point(x: Double($0.offset + 1), y: side.value($0.element)) }
        let end = overview.projectedEnd(side).map { OverlayLineChart.Point(x: Double(overview.length), y: $0) }
        return OverlayLineChart(
            points: points,
            comparison: before,
            projectedEnd: end,
            length: 1...Double(max(2, overview.length)),
            axis: axis(overview),
            showsZero: side == .net && (points + before).contains { $0.y < 0 },
            selection: $selection,
            accessibilityLabel: String(format: String(localized: "analytics.chart.label"), side.title),
            accessibilityValue: { spoken($0, in: overview) }
        )
        .id(side)
    }

    private func spoken(_ position: Double, in overview: PeriodOverview) -> String {
        let reading = overview.reading(day: Int(position.rounded()), side: side)
        let amount = money(reading.value ?? reading.previous ?? 0)
        return String(format: String(localized: "insights.pairFormat"), amount, caption(of: reading, in: overview))
    }

    /// The month by its days, a week by its weekdays, a quarter and a year by their months.
    private func axis(_ overview: PeriodOverview) -> [OverlayLineChart.AxisLabel] {
        let calendar = AppCalendar.current
        var labels: [OverlayLineChart.AxisLabel] = []
        for number in 1...max(1, overview.length) where number != overview.today {
            let date = overview.date(ofDay: number, calendar: calendar)
            let text: String?
            switch overview.granularity {
            case .week:
                text = date.formatted(.dateTime.weekday(.abbreviated))
            case .month:
                text = [1, 8, 16, 24, overview.length].contains(number) ? String(number) : nil
            case .quarter:
                text = calendar.component(.day, from: date) == 1 ? date.formatted(.dateTime.month(.abbreviated)) : nil
            case .year:
                let isQuarterStart = calendar.component(.day, from: date) == 1 && calendar.component(.month, from: date) % 3 == 1
                text = isQuarterStart ? date.formatted(.dateTime.month(.abbreviated)) : nil
            case .allTime:
                text = nil
            }
            if let text { labels.append(.init(x: Double(number), text: text)) }
        }
        labels.append(.init(x: Double(overview.today), text: String(localized: "chart.today"), isCurrent: true))
        return labels.sorted { $0.x < $1.x }
    }

    // MARK: - The legend

    private func legend(_ overview: PeriodOverview) -> some View {
        let calendar = AppCalendar.current
        let key = overview.granularity.groupingKey(for: overview.start, calendar: calendar)
        let current = overview.granularity.shortHeading(for: key)
        let previous = overview.granularity.shortHeading(for: overview.granularity.previousPeriodKey(before: key), isPrevious: true)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.lg) { legendItems(overview, current: current, previous: previous) }
            VStack(alignment: .leading, spacing: AppSpacing.xs) { legendItems(overview, current: current, previous: previous) }
        }
        .font(AppTypography.caption)
        .foregroundStyle(AppColors.Text.secondary)
        // The chart says it all to VoiceOver.
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func legendItems(_ overview: PeriodOverview, current: String, previous: String) -> some View {
        legendItem(
            overview.projectedEnd(side).map {
                String(format: String(localized: "analytics.legend.projected"), current, money($0))
            } ?? current,
            color: AppColors.accent
        )
        if let whole = overview.previous.last {
            legendItem(
                String(format: String(localized: "insights.pairFormat"), previous, money(side.value(whole))),
                color: AppColors.Text.tertiary
            )
        }
    }

    private func legendItem(_ text: String, color: Color) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Capsule()
                .fill(color)
                .frame(width: AppSpacing.md, height: AppSpacing.xxs)
            Text(text)
        }
    }

    // MARK: - Ten

    private var questions: [String] {
        guard let overview, let before = overview.previousToday else { return [] }
        let rose = side.value(overview.now) > side.value(before)
        switch side {
        case .expenses:
            return [
                String(localized: rose ? "analytics.ask.expensesUp" : "analytics.ask.expensesDown"),
                String(localized: "analytics.ask.save"),
            ]
        case .income:
            return [String(localized: rose ? "analytics.ask.incomeUp" : "analytics.ask.incomeDown")]
        case .net:
            return [String(localized: "analytics.ask.net"), String(localized: "analytics.ask.save")]
        }
    }

    private func money(_ amount: Double) -> String {
        AnalyticsMoney.text(amount, currency: currency, hidden: amountsHidden)
    }
}

/// An amount inside a sentence on Analytics: rounded to whole units and never broken across lines,
/// or its dots while amounts are hidden.
enum AnalyticsMoney {
    static func text(_ amount: Double, currency: String, hidden: Bool) -> String {
        guard !hidden else { return Formatting.hiddenAmount(currency: currency) }
        let rounded = abs(amount) >= 100 ? amount.rounded() : amount
        return Formatting.formatCurrencySmart(rounded, currency: currency)
            .replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

extension PeriodOverview.Side {
    var title: String {
        switch self {
        case .expenses: String(localized: "insights.expenses")
        case .income:   String(localized: "insights.income")
        case .net:      String(localized: "analytics.side.net")
        }
    }

    /// The page of its periods.
    var focus: SummaryDetailFocus {
        switch self {
        case .expenses: .expenses
        case .income:   .income
        case .net:      .netFlow
        }
    }

    var chartSeries: [PeriodChartSeries] { focus.chartSeries }
}

extension InsightGranularity {
    /// A period's name in the chart's legend: "December", "This week", "Q4 2026", "2026".
    nonisolated func shortHeading(for key: String, isPrevious: Bool = false) -> String {
        switch self {
        case .week:
            return String(localized: isPrevious ? "analytics.lastWeek" : "analytics.thisWeek")
        case .month:
            return periodStart(for: key).formatted(.dateTime.month(.wide)).capitalizedFirstLetter
        case .quarter, .year, .allTime:
            return periodLabel(for: key)
        }
    }
}
