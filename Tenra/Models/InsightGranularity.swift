//
//  InsightGranularity.swift
//  Tenra
//
//  Phase 18: Financial Insights — Granularity-based time filter
//  Replaces TimeFilter in the Insights module.
//  Data is always computed for ALL TIME; only the grouping changes.
//

import Foundation

// MARK: - InsightGranularity

/// Controls how insight data is grouped and displayed.
/// The underlying data always spans ALL transactions; granularity
/// determines the bucket size used for charts and comparisons.
enum InsightGranularity: String, CaseIterable, Identifiable {
    case week       // Last 52 weeks (rolling 1 year)
    case month      // All months from first transaction
    case quarter    // All quarters from first transaction
    case year       // All years from first transaction
    case allTime    // Single summary bucket

    nonisolated var id: String { rawValue }

    // MARK: - Display

    /// Localised display name shown in the picker
    nonisolated var displayName: String {
        switch self {
        case .week:    return String(localized: "insights.granularity.week")
        case .month:   return String(localized: "insights.granularity.month")
        case .quarter: return String(localized: "insights.granularity.quarter")
        case .year:    return String(localized: "insights.granularity.year")
        case .allTime: return String(localized: "insights.granularity.allTime")
        }
    }

    /// Short label used in compact UI contexts
    nonisolated var shortName: String {
        switch self {
        case .week:    return String(localized: "insights.granularity.week.short")
        case .month:   return String(localized: "insights.granularity.month.short")
        case .quarter: return String(localized: "insights.granularity.quarter.short")
        case .year:    return String(localized: "insights.granularity.year.short")
        case .allTime: return String(localized: "insights.granularity.allTime.short")
        }
    }

    // MARK: - Chart Layout

    /// Preferred width per data point in the scrollable chart.
    nonisolated var pointWidth: CGFloat {
        switch self {
        case .week:    return 28
        case .month:   return 50
        case .quarter: return 80
        case .year:    return 100
        case .allTime: return 160
        }
    }

    // MARK: - Comparison Period Name

    /// Label used in MoM/YoY comparison strings ("vs prev. month", etc.)
    nonisolated var comparisonPeriodName: String {
        switch self {
        case .week:    return String(localized: "insights.granularity.prev.week")
        case .month:   return String(localized: "insights.granularity.prev.month")
        case .quarter: return String(localized: "insights.granularity.prev.quarter")
        case .year:    return String(localized: "insights.granularity.prev.year")
        case .allTime: return ""
        }
    }

    /// `comparisonPeriodName` for a comparison with `previousPeriodToDate`: "vs the same day of
    /// last month" while the current period runs, the plain name on its last day.
    nonisolated func comparisonToDateName(now: Date = Date()) -> String {
        guard let previous = previousPeriodToDate(now: now), !previous.isWhole else { return comparisonPeriodName }
        switch self {
        case .week:    return String(localized: "insights.granularity.toDate.week")
        case .month:   return String(localized: "insights.granularity.toDate.month")
        case .quarter: return String(localized: "insights.granularity.toDate.quarter")
        case .year:    return String(localized: "insights.granularity.toDate.year")
        case .allTime: return ""
        }
    }

    // MARK: - Date Range

    /// Returns `(start, end)` covering the data window for this granularity.
    /// `end` is always exclusive (the first instant AFTER the window).
    ///
    /// - Parameter firstTransactionDate: earliest transaction date in the store.
    ///   Used to determine how far back to go for month/quarter/year.
    ///   Pass `nil` to fall back to a sensible default.
    /// - Parameter calendar: the week start; an insights pass passes its own (`DataSnapshot.calendar`).
    nonisolated func dateRange(firstTransactionDate: Date?, calendar: Calendar = AppCalendar.current) -> (start: Date, end: Date) {
        let now = Date()
        let end = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        switch self {
        case .week:
            // Last 52 weeks (rolling ~1 year)
            let start = calendar.date(byAdding: .weekOfYear, value: -52, to: calendar.startOfWeek(for: now))!
            return (start, end)

        case .month:
            let earliest = firstTransactionDate ?? calendar.date(byAdding: .month, value: -12, to: now)!
            let start = calendar.startOfMonth(for: earliest)
            return (start, end)

        case .quarter:
            let earliest = firstTransactionDate ?? calendar.date(byAdding: .month, value: -12, to: now)!
            let start = calendar.startOfQuarter(for: earliest)
            return (start, end)

        case .year:
            let earliest = firstTransactionDate ?? calendar.date(byAdding: .year, value: -3, to: now)!
            var comps = calendar.dateComponents([.year], from: earliest)
            comps.month = 1; comps.day = 1
            let start = calendar.date(from: comps) ?? earliest
            return (start, end)

        case .allTime:
            let earliest = firstTransactionDate ?? now
            return (earliest, end)
        }
    }

    // MARK: - Grouping Key

    /// Returns a stable string key for bucketing a date into this granularity's period.
    /// Pass a `calendar` hoisted out of the loop when bucketing many dates (`AppCalendar.current` builds one per call).
    nonisolated func groupingKey(for date: Date, calendar: Calendar = AppCalendar.current) -> String {
        switch self {
        case .week:
            // Week of the calendar (its first weekday): "yyyy-Www" e.g. "2024-W03"
            let weekOfYear = calendar.component(.weekOfYear, from: date)
            let year = calendar.component(.yearForWeekOfYear, from: date)
            return String(format: "%04d-W%02d", year, weekOfYear)

        case .month:
            let y = calendar.component(.year, from: date)
            let m = calendar.component(.month, from: date)
            return String(format: "%04d-%02d", y, m)

        case .quarter:
            let y = calendar.component(.year, from: date)
            let m = calendar.component(.month, from: date)
            let q = (m - 1) / 3 + 1
            return String(format: "%04d-Q%d", y, q)

        case .year:
            let y = calendar.component(.year, from: date)
            return String(format: "%04d", y)

        case .allTime:
            return "all"
        }
    }

    // MARK: - Period Start Date for a Key

    /// Returns the start `Date` of the period represented by `key`. A pass that walks many keys
    /// passes its `calendar`, so every key starts on the same first weekday.
    nonisolated func periodStart(for key: String, calendar: Calendar = AppCalendar.current) -> Date {
        switch self {
        case .week:
            // "2024-W03"
            let parts = key.split(separator: "-W")
            guard parts.count == 2,
                  let year = Int(parts[0]),
                  let week = Int(parts[1]) else { return Date() }
            var comps = DateComponents()
            comps.yearForWeekOfYear = year
            comps.weekOfYear = week
            comps.weekday = calendar.firstWeekday
            return calendar.date(from: comps) ?? Date()

        case .month:
            // "2024-02"
            let parts = key.split(separator: "-")
            guard parts.count == 2,
                  let year = Int(parts[0]),
                  let month = Int(parts[1]) else { return Date() }
            let comps = DateComponents(year: year, month: month, day: 1)
            return calendar.date(from: comps) ?? Date()

        case .quarter:
            // "2024-Q1"
            let parts = key.split(separator: "-Q")
            guard parts.count == 2,
                  let year = Int(parts[0]),
                  let quarter = Int(parts[1]) else { return Date() }
            let month = (quarter - 1) * 3 + 1
            let comps = DateComponents(year: year, month: month, day: 1)
            return calendar.date(from: comps) ?? Date()

        case .year:
            // "2024"
            guard let year = Int(key) else { return Date() }
            let comps = DateComponents(year: year, month: 1, day: 1)
            return calendar.date(from: comps) ?? Date()

        case .allTime:
            return Date.distantPast
        }
    }

    // MARK: - Period Label for a Key

    /// Human-readable label shown on charts / breakdown list.
    nonisolated func periodLabel(for key: String, locale: Locale = .current, calendar: Calendar = AppCalendar.current) -> String {
        let date = periodStart(for: key, calendar: calendar)
        switch self {
        case .week:
            // "3 Jan" (current year) or "3 Jan'25" (other year)
            // Year suffix is required to keep labels unique across the 52-week window which
            // spans two calendar years, e.g. Jan 2025 and Jan 2026 overlap.
            let df = DateFormatter()
            df.locale = locale
            df.dateFormat = DateFormatter.dateFormat(fromTemplate: "dMMM", options: 0, locale: locale)
            let weekYear = calendar.component(.yearForWeekOfYear, from: date)
            let currentYear = calendar.component(.yearForWeekOfYear, from: Date())
            let dayMonth = df.string(from: date)
            return weekYear == currentYear
                ? dayMonth
                : "\(dayMonth)'\(String(format: "%02d", weekYear % 100))"

        case .month:
            // "Май 2024" — full month name, first letter capitalized (locales like
            // Russian return lowercase month names).
            let df = DateFormatter()
            df.locale = locale
            df.dateFormat = DateFormatter.dateFormat(fromTemplate: "MMMMyyyy", options: 0, locale: locale)
            return df.string(from: date).capitalizedFirstLetter

        case .quarter:
            // "Q1 2024"
            let year = calendar.component(.year, from: date)
            let month = calendar.component(.month, from: date)
            let quarter = (month - 1) / 3 + 1
            return "Q\(quarter) \(year)"

        case .year:
            // "2024"
            let year = calendar.component(.year, from: date)
            return "\(year)"

        case .allTime:
            return String(localized: "insights.granularity.allTime")
        }
    }

    // MARK: - Banner Label (full, no abbreviations)

    /// Banner-friendly label — used in chart selection banners where the
    /// axis-style abbreviations ("ЯНВ" / "W03" / "Q1") are too compact. Shows
    /// the full month name + year for `.month`, a full week range for `.week`,
    /// and matches `periodLabel` for the others (which are already non-abbreviated).
    nonisolated func bannerLabel(for key: String, locale: Locale = .current) -> String {
        switch self {
        case .week:
            return Self.weekBannerLabel(startingOn: periodStart(for: key), locale: locale)
        case .month, .quarter, .year, .allTime:
            return periodLabel(for: key, locale: locale)
        }
    }

    // MARK: - Heading Label (full, capitalized, no abbreviations)

    /// Label for contexts where a date acts as a **heading / title** — breakdown
    /// list rows, period-comparison cards, deep-dive subtitles. Always capitalized
    /// and never abbreviated (full month names, full week range), unlike the
    /// axis-oriented `periodLabel` which abbreviates `.week` for space.
    /// `.month`/`.quarter`/`.year`/`.allTime` already match `periodLabel`.
    nonisolated func headingLabel(for key: String, locale: Locale = .current) -> String {
        bannerLabel(for: key, locale: locale).capitalizedFirstLetter
    }

    /// A week from its first day to its seventh, each a day date with its year
    /// ("3 ноября 2026 – 9 ноября 2026"): the `.week` banner, and Ten's summary of a week it
    /// writes again after a format change (`AssistantNoticeText`).
    nonisolated static func weekBannerLabel(startingOn start: Date, locale: Locale = .current) -> String {
        let end = AppCalendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        return "\(DateFormatters.day(start, includeYear: true, locale: locale)) – \(DateFormatters.day(end, includeYear: true, locale: locale))"
    }

    // MARK: - SF Symbol icon

    /// SF Symbol name representing this granularity in pickers and menus.
    nonisolated var icon: String {
        switch self {
        case .week:    return "calendar.badge.clock"
        case .month:   return "calendar"
        case .quarter: return "calendar.badge.plus"
        case .year:    return "chart.line.uptrend.xyaxis"
        case .allTime: return "infinity"
        }
    }

    // MARK: - Granularity-Aware Insight Titles

    /// Card title for the period-over-period spending change insight.
    /// "Monthly Spending Change" for month, "Weekly Spending" for week, etc.
    nonisolated var monthOverMonthTitle: String {
        switch self {
        case .week:    return String(localized: "insights.monthOverMonth.week")
        case .month:   return String(localized: "insights.monthOverMonth.month")
        case .quarter: return String(localized: "insights.monthOverMonth.quarter")
        case .year:    return String(localized: "insights.monthOverMonth.year")
        case .allTime: return String(localized: "insights.monthOverMonth.month")
        }
    }

    /// Section header for a period-by-period breakdown list, matching the selected
    /// granularity ("Weekly / Monthly / Quarterly / Yearly Breakdown").
    nonisolated var breakdownTitle: String {
        switch self {
        case .week:    return String(localized: "insights.breakdown.week")
        case .month:   return String(localized: "insights.breakdown.month")
        case .quarter: return String(localized: "insights.breakdown.quarter")
        case .year:    return String(localized: "insights.breakdown.year")
        case .allTime: return String(localized: "insights.breakdown.month")
        }
    }

    /// Card title for the total recurring cost insight.
    nonisolated var totalRecurringTitle: String {
        switch self {
        case .week:    return String(localized: "insights.totalRecurring.week")
        case .month:   return String(localized: "insights.totalRecurring.month")
        case .quarter: return String(localized: "insights.totalRecurring.quarter")
        case .year:    return String(localized: "insights.totalRecurring.year")
        case .allTime: return String(localized: "insights.totalRecurring.month")
        }
    }

    // MARK: - Period End Date for a Key

    /// Returns the exclusive end `Date` for the period identified by `key`.
    /// Exclusive end is the first instant after the period completes (same convention as `dateRange()`).
    nonisolated func periodEnd(for key: String, calendar: Calendar = AppCalendar.current) -> Date {
        let start = periodStart(for: key, calendar: calendar)
        switch self {
        case .week:    return calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? start
        case .month:   return calendar.date(byAdding: .month,      value: 1, to: start) ?? start
        case .quarter: return calendar.date(byAdding: .month,      value: 3, to: start) ?? start
        case .year:    return calendar.date(byAdding: .year,       value: 1, to: start) ?? start
        case .allTime: return Date()
        }
    }

    // MARK: - Current Period Key

    /// Returns the grouping key for the current (today's) period.
    nonisolated var currentPeriodKey: String { groupingKey(for: Date()) }

    /// Returns the grouping key for the period immediately preceding `key` at this
    /// granularity. Generalises `previousPeriodKey` (which is anchored to "now") so a
    /// deep-dive opened from a *selected* (non-current) period can compute its own
    /// previous-bucket comparison. Anchoring at one day before the period start lands
    /// reliably in the prior bucket for day/week/month/quarter/year.
    nonisolated func previousPeriodKey(before key: String) -> String {
        let start = periodStart(for: key)
        let anchor = AppCalendar.current.date(byAdding: .day, value: -1, to: start) ?? start
        return groupingKey(for: anchor)
    }

    /// Returns the grouping key for the previous period (used for MoP comparison).
    nonisolated var previousPeriodKey: String {
        let calendar = AppCalendar.current
        let now = Date()
        let prev: Date
        switch self {
        case .week:    prev = calendar.date(byAdding: .weekOfYear, value: -1, to: now)!
        case .month:   prev = calendar.date(byAdding: .month, value: -1, to: now)!
        case .quarter: prev = calendar.date(byAdding: .month, value: -3, to: now)!
        case .year:    prev = calendar.date(byAdding: .year, value: -1, to: now)!
        case .allTime: prev = now
        }
        return groupingKey(for: prev)
    }

    /// The days of the previous period to compare the running one with: from its start to the
    /// same day, today counted ("1–11 November" on 11 December), the end exclusive. The whole
    /// period on the last day of the current one. Nil for `.allTime`.
    ///
    /// A running period against a whole previous one always looks like a saving in its first
    /// half: "Expenses ↓33%" on 11 December against all of November.
    nonisolated func previousPeriodToDate(now: Date = Date()) -> (start: Date, end: Date, isWhole: Bool)? {
        let calendar = AppCalendar.current
        let (component, step): (Calendar.Component, Int)
        switch self {
        case .week:    (component, step) = (.day, -7)
        case .month:   (component, step) = (.month, -1)
        case .quarter: (component, step) = (.month, -3)
        case .year:    (component, step) = (.year, -1)
        case .allTime: return nil
        }
        let today = calendar.startOfDay(for: now)
        let currentKey = groupingKey(for: today)
        let previousKey = previousPeriodKey(before: currentKey)
        let start = periodStart(for: previousKey)
        let wholeEnd = periodEnd(for: previousKey)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              tomorrow < periodEnd(for: currentKey),
              let sameDay = calendar.date(byAdding: component, value: step, to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: sameDay),
              end < wholeEnd
        else { return (start, wholeEnd, true) }
        return (start, end, false)
    }

    /// Heading of `previousPeriodToDate`: "1 ноября – 11 ноября 2026", or the period's own
    /// heading when it is whole.
    nonisolated func previousPeriodToDateLabel(now: Date = Date()) -> String {
        guard let previous = previousPeriodToDate(now: now), !previous.isWhole,
              let last = AppCalendar.current.date(byAdding: .day, value: -1, to: previous.end)
        else { return headingLabel(for: previousPeriodKey(before: groupingKey(for: now))) }
        // The first day of a period: one day against one.
        if last <= previous.start { return DateFormatters.day(last, includeYear: true) }
        return "\(DateFormatters.day(previous.start, includeYear: false)) – \(DateFormatters.day(last, includeYear: true))"
    }

    // MARK: - Current Bucket Range
    //
    // `dateRange()` returns the FULL data window (used for charts: e.g. `.month`
    // = all months from first transaction). `currentBucketRange()` returns ONLY
    // the current period (this month / this quarter / this year / last 7 days /
    // all-time), used for the totals card and any "current period" metric.

    /// Range covering the current bucket only:
    /// - `.week`     → last 7 days (rolling)
    /// - `.month`    → current calendar month
    /// - `.quarter`  → current calendar quarter
    /// - `.year`     → current calendar year
    /// - `.allTime`  → full data window (same as `dateRange`)
    nonisolated func currentBucketRange(now: Date = Date()) -> (start: Date, end: Date) {
        let calendar = AppCalendar.current
        let endOfDay = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now)!)

        switch self {
        case .week:
            let start = calendar.date(byAdding: .day, value: -7, to: endOfDay)!
            return (start, endOfDay)

        case .month:
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
            let end = calendar.date(byAdding: .month, value: 1, to: start)!
            return (start, end)

        case .quarter:
            let m = calendar.component(.month, from: now)
            let qMonth = ((m - 1) / 3) * 3 + 1
            var comps = calendar.dateComponents([.year], from: now)
            comps.month = qMonth
            comps.day = 1
            let start = calendar.date(from: comps)!
            let end = calendar.date(byAdding: .month, value: 3, to: start)!
            return (start, end)

        case .year:
            var comps = calendar.dateComponents([.year], from: now)
            comps.month = 1
            comps.day = 1
            let start = calendar.date(from: comps)!
            let end = calendar.date(byAdding: .year, value: 1, to: start)!
            return (start, end)

        case .allTime:
            return dateRange(firstTransactionDate: nil)
        }
    }

    /// Range covering the previous bucket — the period right before
    /// `currentBucketRange`. Used for MoM/QoQ/YoY-style comparisons in the
    /// totals card. For `.allTime` this returns a zero-length range
    /// (no comparison possible).
    nonisolated func previousBucketRange(now: Date = Date()) -> (start: Date, end: Date) {
        let (curStart, _) = currentBucketRange(now: now)
        let calendar = AppCalendar.current

        switch self {
        case .week:
            let prevStart = calendar.date(byAdding: .day, value: -7, to: curStart)!
            return (prevStart, curStart)
        case .month:
            let prevStart = calendar.date(byAdding: .month, value: -1, to: curStart)!
            return (prevStart, curStart)
        case .quarter:
            let prevStart = calendar.date(byAdding: .month, value: -3, to: curStart)!
            return (prevStart, curStart)
        case .year:
            let prevStart = calendar.date(byAdding: .year, value: -1, to: curStart)!
            return (prevStart, curStart)
        case .allTime:
            return (curStart, curStart)
        }
    }

    /// Human-readable label for the current bucket
    /// ("May 2026", "Q2 2026", "2026", localised "Last 7 days", "All time").
    nonisolated func currentBucketLabel(locale: Locale = .current, now: Date = Date()) -> String {
        let calendar = AppCalendar.current
        switch self {
        case .week:
            return String(localized: "insights.bucket.week.label")
        case .month:
            let df = DateFormatter()
            df.locale = locale
            df.dateFormat = DateFormatter.dateFormat(fromTemplate: "MMMMyyyy", options: 0, locale: locale)
            // Locales like Russian return lowercase month names ("май 2026"); the
            // summary card wants a capitalized first letter ("Май 2026").
            return df.string(from: now).capitalizedFirstLetter
        case .quarter:
            let m = calendar.component(.month, from: now)
            let q = (m - 1) / 3 + 1
            let y = calendar.component(.year, from: now)
            return "Q\(q) \(y)"
        case .year:
            return "\(calendar.component(.year, from: now))"
        case .allTime:
            return String(localized: "insights.granularity.allTime")
        }
    }
}

// MARK: - Calendar helpers

private extension Calendar {
    nonisolated func startOfWeek(for date: Date) -> Date {
        let comps = dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return self.date(from: comps) ?? date
    }

    nonisolated func startOfMonth(for date: Date) -> Date {
        let comps = dateComponents([.year, .month], from: date)
        return self.date(from: comps) ?? date
    }

    nonisolated func startOfQuarter(for date: Date) -> Date {
        let m = component(.month, from: date)
        let qStartMonth = ((m - 1) / 3) * 3 + 1
        var comps = dateComponents([.year], from: date)
        comps.month = qStartMonth
        comps.day = 1
        return self.date(from: comps) ?? date
    }
}
