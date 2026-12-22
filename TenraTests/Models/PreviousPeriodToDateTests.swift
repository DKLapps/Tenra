//
//  PreviousPeriodToDateTests.swift
//  TenraTests
//
//  A running month was compared with all of the previous one, so on 11 December the expenses
//  read "33% less" than in November. The previous period now counts up to the same day.
//

import Testing
import Foundation
@testable import Tenra

struct PreviousPeriodToDateTests {

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 15) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    private func window(_ granularity: InsightGranularity, _ now: Date) throws -> [String] {
        let window = try #require(granularity.previousPeriodToDate(now: now))
        let formatter = DateFormatters.dateFormatter
        return [formatter.string(from: window.start), formatter.string(from: window.end), window.isWhole ? "whole" : "part"]
    }

    @Test("A month counts up to the same day, today included")
    func month() throws {
        #expect(try window(.month, day(2026, 12, 11)) == ["2026-11-01", "2026-11-12", "part"])
        #expect(try window(.month, day(2026, 1, 5)) == ["2025-12-01", "2025-12-06", "part"])
    }

    @Test("A shorter previous month counts whole, and so does any on the last day")
    func monthEnds() throws {
        #expect(try window(.month, day(2026, 3, 29)) == ["2026-02-01", "2026-03-01", "whole"])
        #expect(try window(.month, day(2026, 12, 30)) == ["2026-11-01", "2026-12-01", "whole"])
        #expect(try window(.month, day(2026, 2, 28)) == ["2026-01-01", "2026-02-01", "whole"])
        #expect(try window(.month, day(2026, 2, 27)) == ["2026-01-01", "2026-01-28", "part"])
    }

    @Test("A quarter and a year count up to the same day too; all time has nothing before it")
    func otherPeriods() throws {
        #expect(try window(.quarter, day(2026, 5, 10)) == ["2026-01-01", "2026-02-11", "part"])
        #expect(try window(.year, day(2026, 12, 11)) == ["2025-01-01", "2025-12-12", "part"])
        let allTime = InsightGranularity.allTime.previousPeriodToDate(now: try day(2026, 5, 10))
        #expect(allTime?.isWhole == nil)
    }

    @Test("The previous totals leave out what came after that day")
    func totals() throws {
        func tx(_ id: String, _ date: String, _ amount: Double, _ type: TransactionType = .expense) -> Transaction {
            Transaction(id: id, date: date, description: "", amount: amount, currency: "KZT",
                        type: type, category: "Food", accountId: "a1")
        }
        let totals = InsightsService.previousTotalsToDate(.month, transactions: [
            tx("before", "2026-10-31", 1), tx("first", "2026-11-01", 10), tx("same", "2026-11-11", 100),
            tx("after", "2026-11-12", 1_000), tx("pay", "2026-11-10", 5_000, .income),
            tx("late", "2026-11-25", 7_000, .income), tx("current", "2026-12-05", 10_000)
        ], baseCurrency: "KZT", now: try day(2026, 12, 11))
        #expect(totals.expenses == 110)
        #expect(totals.income == 5_000)
    }
}
