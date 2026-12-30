//
//  PeriodOverview.swift
//  Tenra
//
//  How the running period goes: the first thing Analytics shows (docs/domains/insights.md §The
//  screen). Its income and expenses day by day as running totals, over what the period before it
//  had by the same day, with the month's projected end; and what each category and merchant took by
//  the same day of the period before, for the differences under the chart.
//
//  Pure, off the main actor, from the pass's counted transactions (CountedMoney).
//

import Foundation

nonisolated struct PeriodOverview: Equatable, Sendable {

    /// Income and expenses in the base currency.
    struct Totals: Equatable, Sendable {
        var income = 0.0
        var expenses = 0.0

        var net: Double { income - expenses }

        static func + (lhs: Totals, rhs: Totals) -> Totals {
            Totals(income: lhs.income + rhs.income, expenses: lhs.expenses + rhs.expenses)
        }
    }

    /// What the chart shows.
    enum Side: String, CaseIterable, Sendable {
        case expenses, income, net

        func value(_ totals: Totals) -> Double {
            switch self {
            case .expenses: totals.expenses
            case .income:   totals.income
            case .net:      totals.net
            }
        }

        /// More of it is better.
        var moreIsGood: Bool { self != .expenses }
    }

    let granularity: InsightGranularity
    /// The period's first day.
    let start: Date
    /// Days in the period.
    let length: Int
    /// The running totals at the end of each day of the period, up to today.
    let current: [Totals]
    /// What the previous period had by the same day, for each day of this one
    /// (`InsightGranularity.previousPeriodToDate`): the last is the whole of it. Empty when it was
    /// not recorded from its first day.
    let previous: [Totals]
    /// Where the month ends (`MonthProjection`); nil for other periods and in the first two weeks.
    let projected: Totals?
    /// Whether the projection knows of income still to come: without it the projected income is only
    /// what has arrived.
    let expectsIncome: Bool
    /// What each category (`categoryKey`) and merchant took by the same day of the previous period.
    let previousByCategory: [String: Double]
    let previousByMerchant: [String: Double]
    /// Realized income and expenses recorded in the period.
    let records: Int
    /// Days since the first record, today counted.
    let recordedDays: Int

    /// Today's place in the period, from 1.
    var today: Int { current.count }
    var isComparable: Bool { !previous.isEmpty }
    var now: Totals { current.last ?? Totals() }
    var previousToday: Totals? { isComparable && today <= previous.count ? previous[today - 1] : nil }

    /// The day `number` of the period (from 1).
    func date(ofDay number: Int, calendar: Calendar = AppCalendar.current) -> Date {
        calendar.date(byAdding: .day, value: number - 1, to: start) ?? start
    }

    // MARK: - Reading the chart

    /// What the chart says of a day: up to today what there was, after it the way to the projected end.
    struct Reading: Equatable, Sendable {
        let day: Int
        let value: Double?
        let isProjected: Bool
        let previous: Double?
    }

    func reading(day: Int, side: Side) -> Reading {
        let day = min(max(1, day), length)
        let before = isComparable ? side.value(previous[min(day, previous.count) - 1]) : nil
        guard day > today else {
            return Reading(day: day, value: side.value(current[day - 1]), isProjected: false, previous: before)
        }
        guard let end = projectedEnd(side), length > today else {
            return Reading(day: day, value: nil, isProjected: true, previous: before)
        }
        let start = side.value(now)
        let way = Double(day - today) / Double(length - today)
        return Reading(day: day, value: start + (end - start) * way, isProjected: true, previous: before)
    }

    /// The projected end of a side: expenses always, income and the difference once some income is
    /// expected (before payday "the month ends with 0" is no forecast).
    func projectedEnd(_ side: Side) -> Double? {
        guard let projected else { return nil }
        return side == .expenses || expectsIncome ? side.value(projected) : nil
    }

    // MARK: - Building

    /// History a projection needs: before it the pace is a week's.
    static let projectionMinDays = 14

    /// Days since the first record, today counted; 0 without records.
    static func recordedDays(firstRecord: Date?, now: Date, calendar: Calendar = .current) -> Int {
        guard let firstRecord else { return 0 }
        let first = calendar.startOfDay(for: firstRecord)
        let days = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: now)).day ?? 0
        return max(0, days + 1)
    }

    /// `nil` for all time, which has no period to follow.
    static func build(
        granularity: InsightGranularity,
        transactions: [Transaction],
        firstRecord: Date?,
        baseCurrency: String,
        rates: RateSnapshot,
        projection: MonthProjection?,
        brands: MerchantBrands = .none,
        now: Date = Date()
    ) -> PeriodOverview? {
        guard granularity != .allTime else { return nil }
        let calendar = AppCalendar.current
        let today = calendar.startOfDay(for: now)
        let key = granularity.groupingKey(for: today, calendar: calendar)
        let start = granularity.periodStart(for: key, calendar: calendar)
        let end = granularity.periodEnd(for: key, calendar: calendar)
        let previousStart = granularity.periodStart(for: granularity.previousPeriodKey(before: key), calendar: calendar)
        let days: (Date, Date) -> Int = { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }
        let length = max(1, days(start, end))
        let todayNumber = min(length, max(1, days(start, today) + 1))
        let previousLength = max(1, days(previousStart, start))
        let sameDays = granularity.previousPeriodToDate(now: now).map { days(previousStart, $0.end) } ?? 0

        // Stored days are text: one lookup a row, no date parsed.
        var place: [String: Int] = [:]
        place.reserveCapacity(previousLength + todayNumber)
        for offset in 0..<(previousLength + todayNumber) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: previousStart) else { continue }
            place[FastDateParser.string(from: day)] = offset
        }

        var daily = [Totals](repeating: Totals(), count: previousLength + todayNumber)
        var records = 0
        var byCategory: [String: Double] = [:]
        var byMerchant: [String: Double] = [:]
        var keyByDescription: [String: String] = [:]
        for tx in transactions {
            guard let offset = place[tx.date] else { continue }
            let bucket = InsightsService.moneyBucket(tx.type)
            guard bucket != .none else { continue }
            let amount = InsightsService.resolveAmountToBase(tx, baseCurrency: baseCurrency, rates: rates).amount
            if offset >= previousLength { records += 1 }
            guard bucket == .expense else {
                daily[offset].income += amount
                continue
            }
            daily[offset].expenses += amount
            guard offset < sameDays else { continue }
            byCategory[InsightsService.categoryKey(for: tx), default: 0] += amount
            guard tx.type == .expense else { continue }
            let described: String
            if let cached = keyByDescription[tx.description] {
                described = cached
            } else {
                described = CategorySuggestionService.normalizedMerchant(tx.description)
                keyByDescription[tx.description] = described
            }
            byMerchant[brands.isEmpty ? described : brands.merchant(of: tx, described: described), default: 0] += amount
        }

        func running(_ days: ArraySlice<Totals>) -> [Totals] {
            var total = Totals()
            return days.map { total = total + $0; return total }
        }
        let current = running(daily[previousLength...])
        let isComparable = firstRecord.map { calendar.startOfDay(for: $0) <= previousStart } ?? false
        var previous: [Totals] = []
        if isComparable {
            let before = running(daily[..<previousLength])
            previous = (0..<length).map { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                let count = granularity.previousPeriodToDate(now: day).map { days(previousStart, $0.end) } ?? previousLength
                return before[min(max(1, count), previousLength) - 1]
            }
        }

        let recordedDays = Self.recordedDays(firstRecord: firstRecord, now: now)
        let projected: Totals? = granularity == .month && recordedDays >= projectionMinDays && todayNumber < length
            ? projection.map { Totals(income: (current.last?.income ?? 0) + $0.incomeToCome, expenses: $0.expenses) }
            : nil
        return PeriodOverview(
            granularity: granularity,
            start: start,
            length: length,
            current: current,
            previous: previous,
            projected: projected,
            expectsIncome: (projection?.incomeToCome ?? 0) > 0,
            previousByCategory: isComparable ? byCategory : [:],
            previousByMerchant: isComparable ? byMerchant : [:],
            records: records,
            recordedDays: recordedDays
        )
    }
}
