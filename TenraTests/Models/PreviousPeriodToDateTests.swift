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

    @Test("The heading names the days compared, one date for the first day of a period")
    func headings() throws {
        let first = try day(2026, 12, 1)
        #expect(InsightGranularity.month.previousPeriodToDateLabel(now: first) == DateFormatters.day(try day(2026, 11, 1), includeYear: true))
        #expect(InsightGranularity.month.previousPeriodToDateLabel(now: try day(2026, 12, 11)).contains(" – "))
    }

    /// The insight itself, on today's date: what the previous month spent after the same day is
    /// outside of the comparison.
    @MainActor
    @Test("The spending insight compares with the same days")
    func spendingInsight() throws {
        let month = InsightGranularity.month
        let window = try #require(month.previousPeriodToDate())
        let formatter = DateFormatters.dateFormatter
        func tx(_ id: String, _ date: Date, _ amount: Double) -> Transaction {
            Transaction(id: id, date: formatter.string(from: date), description: "", amount: amount, currency: "KZT",
                        type: .expense, category: "Food", accountId: "a1")
        }
        var transactions = [tx("now", Date(), 50), tx("first", window.start, 100)]
        if !window.isWhole { transactions.append(tx("later", window.end, 1_000)) }
        func point(_ key: String, _ expenses: Double) -> PeriodDataPoint {
            PeriodDataPoint(id: key, granularity: month, key: key, periodStart: month.periodStart(for: key),
                            periodEnd: month.periodEnd(for: key), label: key, income: 0, expenses: expenses, cumulativeBalance: nil)
        }
        let service = InsightsService(
            filterService: TransactionFilterService(),
            queryService: TransactionQueryService(),
            budgetService: CategoryBudgetService(store: nil)
        )
        let insights = service.generateSpendingInsights(
            filtered: transactions, allTransactions: transactions,
            periodSummary: .init(totalIncome: 0, totalExpenses: 50, netFlow: -50),
            timeFilter: TimeFilter(preset: .thisMonth), baseCurrency: "KZT",
            cacheManager: TransactionCacheManager(), currencyService: TransactionCurrencyService(),
            granularity: month,
            periodPoints: [point(month.previousPeriodKey, window.isWhole ? 100 : 1_100), point(month.currentPeriodKey, 50)],
            categories: []
        )
        let change = try #require(insights.first { $0.id == "mom_spending" })
        #expect(change.trend?.changePercent == -50)
    }
}
