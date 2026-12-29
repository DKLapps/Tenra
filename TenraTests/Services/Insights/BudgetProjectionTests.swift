//
//  BudgetProjectionTests.swift
//  TenraTests
//
//  «Projected overspend» promised 664 286 ₸ on a rent budget of 150 000 ₸ paid in full on the 1st,
//  and pushed it: one payment was spread over the month, today did not count as a day passed, and a
//  budget from its own reset day used the calendar month's length. Pins the projection
//  (CategoryBudgetService.projectedSpent) on worked examples.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct BudgetProjectionTests {

    init() {
        CurrencyRateStore.shared.clearAll()
    }

    private static func day(_ text: String) -> Date {
        DateFormatters.dateFormatter.date(from: text)!.addingTimeInterval(12 * 3600)
    }

    private static func budget(
        _ amount: Double, period: CustomCategory.BudgetPeriod = .monthly, resetDay: Int = 1
    ) -> CustomCategory {
        CustomCategory(
            id: "c", name: "Home", colorHex: "#a855f7", type: .expense,
            budgetAmount: amount, budgetPeriod: period, budgetResetDay: resetDay
        )
    }

    private static func tx(_ date: String, _ amount: Double, series: String? = nil) -> Transaction {
        Transaction(
            id: "\(date)-\(amount)", date: date, description: "", amount: amount, currency: "KZT",
            type: .expense, category: "Home", accountId: "a", recurringSeriesId: series
        )
    }

    /// `amount` a day from 1 December through `last`.
    private static func daily(_ amount: Double, through last: Int) -> [Transaction] {
        (1...last).map { tx(String(format: "2026-12-%02d", $0), amount) }
    }

    private func projected(_ category: CustomCategory, _ rows: [Transaction], on today: String) -> Double {
        let now = Self.day(today)
        // Spent so far in December, the period of every case here.
        let spent = rows
            .filter { $0.date >= "2026-12-01" && DateFormatters.dateFormatter.date(from: $0.date)! <= now }
            .reduce(0) { $0 + $1.amount }
        return CategoryBudgetService.projectedSpent(
            for: category, spent: spent, transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(), now: now
        )
    }

    @Test("Rent paid on the 1st is not spread over the month", arguments: ["rent", nil] as [String?])
    func rentIsOnePayment(series: String?) {
        let rows = [Self.tx("2026-12-01", 150_000, series: series)]
        for today in ["2026-12-01", "2026-12-08", "2026-12-16", "2026-12-31"] {
            #expect(projected(Self.budget(150_000), rows, on: today) == 150_000, "\(today)")
        }
    }

    @Test("Spending exactly on budget ends exactly on budget")
    func evenPace() {
        for today in 7...31 {
            let end = projected(Self.budget(124_000), Self.daily(4_000, through: today), on: "2026-12-\(String(format: "%02d", today))")
            #expect(abs(end - 124_000) < 0.01, "day \(today)")
        }
    }

    @Test("A pace over the budget is still projected")
    func realOverspend() {
        #expect(projected(Self.budget(124_000), Self.daily(6_000, through: 10), on: "2026-12-10") == 186_000)
    }

    @Test("Rent beside everyday spending: only the everyday part goes on")
    func rentWithEverydaySpending() {
        let rows = [Self.tx("2026-12-01", 150_000)] + Self.daily(1_000, through: 10)
        #expect(projected(Self.budget(200_000), rows, on: "2026-12-10") == 181_000)
    }

    @Test("A payment already planned in the period is added once, one after it is not")
    func plannedPayment() {
        let rows = [
            Self.tx("2026-11-28", 7_000, series: "net"),
            Self.tx("2026-12-28", 7_000, series: "net"),
            Self.tx("2027-01-28", 7_000, series: "net")
        ]
        #expect(projected(Self.budget(5_000), rows, on: "2026-12-16") == 7_000)
    }

    @Test("Too few days say nothing of a pace")
    func tooEarly() {
        #expect(projected(Self.budget(124_000), Self.daily(6_000, through: 6), on: "2026-12-06") == 36_000)
        let threeShops = ["2026-12-02", "2026-12-07", "2026-12-12"].map { Self.tx($0, 20_000) }
        #expect(projected(Self.budget(124_000), threeShops, on: "2026-12-14") == 60_000)
    }

    @Test("A budget from its own reset day has that period's days, not the calendar month's")
    func resetDayPeriod() {
        // 15 February to 14 March: 28 days, seen from March, a month of 31.
        let days = CategoryBudgetService.periodDays(for: Self.budget(1, resetDay: 15), now: Self.day("2027-03-01"))
        #expect(days.elapsed == 15 && days.total == 28)
        let year = CategoryBudgetService.periodDays(for: Self.budget(1, period: .yearly), now: Self.day("2026-12-16"))
        #expect(year.elapsed == 350 && year.total == 365)
        let week = CategoryBudgetService.periodDays(for: Self.budget(1, period: .weekly), now: Self.day("2026-12-16"))
        #expect(week.total == 7)
    }
}
