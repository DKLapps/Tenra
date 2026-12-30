//
//  ProjectedBalanceTests.swift
//  TenraTests
//
//  «Projected balance» told someone who saves 230 000 ₸ a month that they lose 402 667 ₸ a month,
//  and pushed it: the recurring payments were subtracted twice (as series and again inside the
//  average of all expenses), an income that is not a repeating record was never counted, and a
//  series in another currency went in unconverted. Pins the sum on worked examples: the active
//  series in the base currency, plus an ordinary month without the series' own rows.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct ProjectedBalanceTests {

    init() {
        CurrencyRateStore.shared.clearAll()
    }

    private static let calendar = Calendar.current
    private static let categories = [
        CustomCategory(id: "food", name: "Food", colorHex: "#22c55e", type: .expense),
        CustomCategory(id: "home", name: "Home", colorHex: "#a855f7", type: .expense),
        CustomCategory(id: "salary", name: "Salary", colorHex: "#3b82f6", type: .income)
    ]

    private static func tx(
        _ date: Date, _ amount: Double, _ category: String,
        type: TransactionType = .expense, currency: String = "KZT", series: String? = nil
    ) -> Transaction {
        let day = DateFormatters.dateFormatter.string(from: date)
        return Transaction(
            id: "\(day)-\(category)-\(amount)", date: day, description: category, amount: amount,
            currency: currency, type: type, category: category, accountId: "a", recurringSeriesId: series
        )
    }

    private static func series(
        _ id: String, _ amount: Decimal, _ category: String, currency: String = "KZT"
    ) -> RecurringSeries {
        RecurringSeries(
            id: id, amount: amount, currency: currency, category: category,
            description: id, frequency: .monthly, startDate: "2025-01-01"
        )
    }

    /// From the first day of the month `months` back to today: rent 150 000 on the 1st (a series),
    /// salary 500 000 on the 5th, 4 000 of food a day.
    private static func steadyLife(months: Int, salarySeries: String? = nil) -> [Transaction] {
        let thisMonth = calendar.dateInterval(of: .month, for: Date())!.start
        var day = calendar.date(byAdding: .month, value: -months, to: thisMonth)!
        var rows: [Transaction] = []
        while day <= Date() {
            rows.append(tx(day, 4_000, "Food"))
            switch calendar.component(.day, from: day) {
            case 1: rows.append(tx(day, 150_000, "Home", series: "rent"))
            case 5: rows.append(tx(day, 500_000, "Salary", type: .income, series: salarySeries))
            default: break
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return rows
    }

    private func projectedCard(
        _ transactions: [Transaction], series: [RecurringSeries], balance: Double = 300_000,
        base: String = "KZT", granularity: InsightGranularity = .month
    ) -> Insight? {
        let service = InsightsService(
            filterService: TransactionFilterService(),
            queryService: TransactionQueryService(),
            budgetService: CategoryBudgetService(store: nil)
        )
        let points = service.computePeriodDataPoints(
            transactions: transactions, granularity: granularity, baseCurrency: base
        )
        return service.generateCashFlowInsightsFromPeriodPoints(
            periodPoints: points,
            allTransactions: transactions,
            granularity: granularity,
            baseCurrency: base,
            snapshot: InsightsService.DataSnapshot(
                transactions: transactions,
                categories: Self.categories,
                recurringSeries: series,
                accounts: [Account(id: "a", name: "Card", currency: base, initialBalance: 0, balance: 0)],
                balanceFor: { _ in balance }
            )
        ).first { $0.type == .projectedBalance }
    }

    /// 500 000 of salary less 150 000 of rent and 4 000 a day over months of 28 to 31 days.
    private static let steadyMonth = 226_000.0...238_000.0

    @Test("Someone who saves every month is not told that the money runs out")
    func steadySaverGrows() throws {
        let card = try #require(projectedCard(Self.steadyLife(months: 5), series: [Self.series("rent", 150_000, "Home")]))
        #expect(Self.steadyMonth.contains(card.metric.value))
        #expect(card.severity == .positive)
        #expect(InsightSignalKind.from(card) == nil)
    }

    @Test("A salary counts the same as a repeating record and as one recorded by hand")
    func repeatingSalaryCountsOnce() throws {
        let rent = Self.series("rent", 150_000, "Home")
        let byHand = try #require(projectedCard(Self.steadyLife(months: 5), series: [rent]))
        let repeating = try #require(projectedCard(
            Self.steadyLife(months: 5, salarySeries: "pay"),
            series: [rent, Self.series("pay", 500_000, "Salary")]
        ))
        #expect(abs(byHand.metric.value - repeating.metric.value) < 0.01)
    }

    @Test("A series in another currency is converted")
    func seriesInAnotherCurrency() throws {
        CurrencyRateStore.shared.updateCurrentRates(ExchangeRates(
            pivot: "KZT", rates: ["USD": 500], date: Date(), providerName: "test"
        ))
        let thisMonth = Self.calendar.dateInterval(of: .month, for: Date())!.start
        let rows = (0...3).map { back in
            Self.tx(Self.calendar.date(byAdding: .month, value: -back, to: thisMonth)!, 1_500, "Salary", type: .income, currency: "USD")
        }
        let internet = Self.series("internet", 5_000, "Home")
        let card = try #require(projectedCard(rows, series: [internet], balance: 3_000, base: "USD"))
        #expect(abs(card.metric.value - 1_490) < 0.01)
        #expect(card.severity == .positive)
    }

    @Test("Without a rate there is no card, not a wrong one")
    func noRateNoCard() {
        let internet = Self.series("internet", 20, "Home", currency: "USD")
        #expect(projectedCard(Self.steadyLife(months: 5), series: [internet]) == nil)
    }

    @Test("Money that does run out is still critical and pushed; a fall it covers is not")
    func realShortfall() throws {
        let thisMonth = Self.calendar.dateInterval(of: .month, for: Date())!.start
        let rows = (0...3).flatMap { back -> [Transaction] in
            let start = Self.calendar.date(byAdding: .month, value: -back, to: thisMonth)!
            return [Self.tx(start, 200_000, "Salary", type: .income), Self.tx(start, 350_000, "Food")]
        }
        let short = try #require(projectedCard(rows, series: [], balance: 100_000))
        #expect(short.metric.value == Double(-150_000))
        #expect(short.severity == .critical)
        #expect(InsightSignalKind.from(short) == .lowProjectedBalance)

        let covered = try #require(projectedCard(rows, series: [], balance: 1_000_000))
        #expect(covered.metric.value == Double(-150_000))
        #expect(covered.severity == .neutral)
        #expect(InsightSignalKind.from(covered) == nil)

        // The same month on every scale.
        #expect(projectedCard(rows, series: [], granularity: .quarter)?.metric.value == Double(-450_000))
        #expect(projectedCard(rows, series: [], granularity: .week)?.metric.value == Double(-35_000))
    }

    @Test("No card without a full month of records, or without any income")
    func nothingToProject() {
        #expect(projectedCard(Self.steadyLife(months: 0), series: []) == nil)
        let spendingOnly = Self.steadyLife(months: 5).filter { $0.type == .expense }
        #expect(projectedCard(spendingOnly, series: [Self.series("rent", 150_000, "Home")]) == nil)
    }

    @Test("The month under way and a first month that began midway are left out")
    func onlyFullMonths() throws {
        let day = { (text: String) in DateFormatters.dateFormatter.date(from: text)! }
        let rows = [
            Self.tx(day("2026-10-20"), 90_000, "Food"),
            Self.tx(day("2026-11-05"), 500_000, "Salary", type: .income),
            Self.tx(day("2026-11-20"), 100_000, "Food"),
            Self.tx(day("2026-11-21"), 150_000, "Home", series: "rent"),
            Self.tx(day("2026-12-03"), 70_000, "Food")
        ]
        let month = try #require(InsightsService.everydayMonth(
            transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(), now: day("2026-12-10")
        ))
        #expect(month == InsightsService.MonthTotals(income: 500_000, expenses: 100_000))
    }
}
