//
//  MerchantPeriodTests.swift
//  TenraTests
//
//  The period picked on a merchant's screen (MerchantDetailView): the calendar month or
//  year of today, or everything.
//

import Foundation
import Testing
@testable import Tenra

struct MerchantPeriodTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func monthIsTheCalendarMonth() {
        let range = MerchantPeriod.month.dateRange(now: date(2026, 12, 19), calendar: calendar)
        #expect(range.start == date(2026, 12, 1))
        #expect(range.end == date(2027, 1, 1))
    }

    @Test func yearIsTheCalendarYear() {
        let range = MerchantPeriod.year.dateRange(now: date(2026, 12, 19), calendar: calendar)
        #expect(range.start == date(2026, 1, 1))
        #expect(range.end == date(2027, 1, 1))
    }

    @Test func allTimeHoldsEverything() {
        let range = MerchantPeriod.allTime.dateRange(now: date(2026, 12, 19), calendar: calendar)
        #expect(range.start == .distantPast)
        #expect(range.end == .distantFuture)
    }

    @Test func storedValuesStay() {
        // Persisted in @AppStorage: renaming a case resets everyone's choice.
        #expect(MerchantPeriod.allCases.map(\.rawValue) == ["month", "year", "allTime"])
    }
}
