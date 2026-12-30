//
//  RightFiguresTests.swift
//  TenraTests
//
//  The worked examples of the Analytics audit (December 2026), one test a card: the figures a
//  person can check by hand. The person below earns 500 000 ₸ on the 5th, pays 150 000 ₸ of rent
//  on the 1st (a series) and spends 4 000 ₸ a day, so on any day of any month: the month's
//  forecast is the rent and 4 000 for each of its days, the recurring payments are 150 000, the
//  daily average does not move, and nothing is out of the ordinary.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct RightFiguresTests {

    init() {
        CurrencyRateStore.shared.clearAll()
    }

    private static let calendar = Calendar.current
    private static let thisMonth = calendar.dateInterval(of: .month, for: Date())!
    private static let categories = [
        CustomCategory(id: "food", name: "Food", colorHex: "#22c55e", type: .expense),
        CustomCategory(id: "home", name: "Home", colorHex: "#a855f7", type: .expense),
        CustomCategory(id: "salary", name: "Salary", colorHex: "#3b82f6", type: .income)
    ]
    private static let rent = series("rent", 150_000, "Home")

    private static func day(_ date: Date) -> String { DateFormatters.dateFormatter.string(from: date) }

    private static func month(_ back: Int) -> Date {
        calendar.date(byAdding: .month, value: -back, to: thisMonth.start)!
    }

    private static func tx(
        _ date: Date, _ amount: Double, _ category: String,
        type: TransactionType = .expense, account: String = "a", to target: String? = nil, series: String? = nil
    ) -> Transaction {
        Transaction(
            id: "\(day(date))-\(category)-\(amount)-\(account)", date: day(date), description: category, amount: amount,
            currency: "KZT", type: type, category: category, accountId: account, targetAccountId: target,
            recurringSeriesId: series
        )
    }

    private static func series(
        _ id: String, _ amount: Decimal, _ category: String, isActive: Bool = true,
        start: String = "2025-01-01", end: String? = nil
    ) -> RecurringSeries {
        RecurringSeries(
            id: id, isActive: isActive, amount: amount, currency: "KZT", category: category,
            description: id, frequency: .monthly, startDate: start, lastGeneratedDate: end
        )
    }

    /// The steady person's records from the first day of the month `months` back to today.
    private static func steadyLife(months: Int, salarySeries: String? = nil) -> [Transaction] {
        var date = month(months)
        var rows: [Transaction] = []
        while date <= Date() {
            rows.append(tx(date, 4_000, "Food"))
            switch calendar.component(.day, from: date) {
            case 1: rows.append(tx(date, 150_000, "Home", series: "rent"))
            case 5: rows.append(tx(date, 500_000, "Salary", type: .income, series: salarySeries))
            default: break
            }
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        return rows
    }

    private func makeService() -> InsightsService {
        InsightsService(
            filterService: TransactionFilterService(),
            queryService: TransactionQueryService(),
            budgetService: CategoryBudgetService(store: nil)
        )
    }

    private func cards(
        _ transactions: [Transaction], series: [RecurringSeries]? = nil,
        accounts: [String: Double] = ["a": 300_000], granularity: InsightGranularity = .month
    ) -> [InsightType: Insight] {
        let series = series ?? [Self.rent]
        let insights = makeService().generateAllInsights(
            granularity: granularity,
            transactions: transactions,
            baseCurrency: "KZT",
            cacheManager: TransactionCacheManager(),
            currencyService: TransactionCurrencyService(),
            snapshot: InsightsService.DataSnapshot(
                transactions: transactions,
                categories: Self.categories,
                recurringSeries: series,
                accounts: accounts.keys.sorted().map { Account(id: $0, name: $0, currency: "KZT", initialBalance: 0, balance: 0) },
                balanceFor: { accounts[$0] ?? 0 }
            ),
            preAggregated: .build(from: transactions, baseCurrency: "KZT", recurringSeries: series)
        ).insights
        return Dictionary(insights.map { ($0.type, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - This month's forecast

    @Test("The month's forecast is the rent once and 4 000 for each day, whatever day it is")
    func spendingForecast() throws {
        let card = try #require(cards(Self.steadyLife(months: 5))[.spendingForecast])
        let days = Self.calendar.range(of: .day, in: .month, for: Date())!.count
        #expect(abs(card.metric.value - Double(150_000 + 4_000 * days)) < 1)
        // Before payday too: the salary is still to come, not missing.
        #expect(card.severity == .positive)
    }

    @Test("One large purchase is not spread over the days ahead")
    func oneOffIsNotAPace() throws {
        let rows = Self.steadyLife(months: 5) + [Self.tx(Date(), 200_000, "Laptop")]
        let pace = try #require(InsightsService.everydayPace(
            transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(), now: Date()
        ))
        #expect(abs(pace - 4_000) < 1)
    }

    @Test("Loan payments are no everyday pace: two alike cannot pass for one")
    func loansAreNotAPace() throws {
        let start = Self.calendar.date(byAdding: .day, value: -20, to: Date())!
        let paid = ["car", "phone"].map {
            Self.tx(start, 60_000, "", type: .loanPayment, to: $0)
        }
        let pace = try #require(InsightsService.everydayPace(
            transactions: Self.steadyLife(months: 5) + paid, baseCurrency: "KZT", rates: RateSnapshot(), now: Date()
        ))
        #expect(abs(pace - 4_000) < 1)
    }

    @Test("What a loan still asks for this month is a payment to come; once paid it is not")
    func unpaidLoanIsPlanned() throws {
        var loan = Account(id: "loan", name: "Car", currency: "KZT", initialBalance: 0, balance: 0)
        loan.loanInfo = LoanInfo(
            bankName: "Bank", loanType: .annuity, originalPrincipal: 1_000_000, remainingPrincipal: 900_000,
            interestRateAnnual: 0, termMonths: 36, startDate: Self.day(Self.month(3)), monthlyPayment: 60_000, paymentDay: 28
        )
        #expect(planned([], accounts: [loan]) == 60_000)
        let part = Self.tx(Date(), 25_000, "", type: .loanPayment, to: "loan")
        #expect(planned([part], accounts: [loan]) == 35_000)
        let rest = Self.tx(Date(), 35_000, "", type: .loanPayment, to: "loan")
        #expect(planned([part, rest], accounts: [loan]) == 0)
    }

    @Test("A charge that came early is not counted again on its day")
    func earlyChargeCountsOnce() throws {
        let now = try #require(Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 12)))
        let internet = Self.series("internet", 9_000, "Home", start: "2026-01-15")
        let early = Self.tx(now, 9_000, "Home", series: "internet")
        #expect(planned([], series: [internet], now: now) == 9_000)
        #expect(planned([early], series: [internet], now: now) == 0)
    }

    private func planned(
        _ transactions: [Transaction], series: [RecurringSeries] = [], accounts: [Account] = [], now: Date = Date()
    ) -> Double {
        InsightsService.plannedPayments(
            transactions: transactions, recurringSeries: series, categories: Self.categories, accounts: accounts,
            baseCurrency: "KZT", rates: RateSnapshot(), after: now,
            before: Self.calendar.dateInterval(of: .month, for: now)!.end
        )
    }

    // MARK: - Recurring payments

    @Test("The recurring payments leave the salary out")
    func recurringIsPaymentsOnly() throws {
        let salary = Self.series("pay", 500_000, "Salary")
        let card = try #require(cards(Self.steadyLife(months: 5, salarySeries: "pay"), series: [Self.rent, salary])[.totalRecurringCost])
        #expect(card.metric.value == 150_000)
    }

    @Test("A subscription changed for another of the same price is no growth")
    func swapIsNoGrowth() {
        let ended = Self.day(Self.calendar.date(byAdding: .month, value: -1, to: Date())!)
        let old = Self.series("old", 5_000, "Home", isActive: false, end: ended)
        let new = Self.series("new", 5_000, "Home", start: ended)
        #expect(growth([Self.rent, old, new]) == nil)
    }

    @Test("A cancelled subscription lowers the recurring payments")
    func cancelledLowers() throws {
        let ended = Self.day(Self.calendar.date(byAdding: .month, value: -1, to: Date())!)
        let gone = Self.series("gone", 50_000, "Home", isActive: false, end: ended)
        let card = try #require(growth([Self.rent, gone]))
        #expect(abs((card.trend?.changePercent ?? 0) - -25) < 0.01)
        #expect(card.severity == .positive)
    }

    private func growth(_ series: [RecurringSeries]) -> Insight? {
        makeService().generateSubscriptionGrowth(
            baseCurrency: "KZT", granularity: .month, recurringSeries: series,
            categories: Self.categories, transactions: []
        )
    }

    // MARK: - Against the same days

    @Test("The daily average and the cash flow of a steady month do not move, before payday too")
    func steadyMonthIsOrdinary() throws {
        let feed = cards(Self.steadyLife(months: 5))
        let average = try #require(feed[.averageDailySpending])
        #expect(abs(average.trend?.changePercent ?? 0) < 7) // 28-day February against 31 days
        let flow = try #require(feed[.netCashFlow])
        #expect(flow.severity != .warning && flow.severity != .critical)
        #expect(feed[.wealthGrowth]?.severity != .warning)
    }

    @Test("All time has nothing before it: no trend, no change of money")
    func allTimeHasNoTrend() {
        let feed = cards(Self.steadyLife(months: 5), granularity: .allTime)
        #expect(feed[.averageDailySpending]?.trend == nil)
        #expect(feed[.totalWealth]?.trend == nil)
        #expect(feed[.wealthGrowth] == nil)
        #expect(feed[.monthOverMonthChange] == nil)
    }

    // MARK: - Cushion

    @Test("The cushion counts full months, so it does not move while a month runs")
    func cushionOverFullMonths() throws {
        let card = try #require(cards(Self.steadyLife(months: 5))[.emergencyFund])
        let days = (1...3).reduce(0) { $0 + Self.calendar.range(of: .day, in: .month, for: Self.month($1))!.count }
        let average = 150_000 + 4_000 * Double(days) / 3
        #expect(abs(card.metric.value - 300_000 / average) < 0.001)
    }

    @Test("No cushion and no spike from a newcomer's first records")
    func newcomer() {
        let feed = cards([Self.tx(Date(), 2_500, "Food")], series: [])
        #expect(feed[.emergencyFund] == nil)
        #expect(feed[.spendingSpike] == nil)
        // One purchase is all of the spending, and no reason to worry.
        #expect(feed[.topSpendingCategory]?.severity == .neutral)
    }

    // MARK: - Trend and idle accounts

    @Test("A category rises only over neighbouring calendar months, the last full one at the end")
    func risingRun() {
        func record(_ month: Int, _ amount: Double) -> InsightsService.InMemoryCategoryMonthTotal {
            InsightsService.InMemoryCategoryMonthTotal(categoryName: "Food", year: 2026, month: month, totalExpenses: amount)
        }
        func run(_ records: [InsightsService.InMemoryCategoryMonthTotal], first: Int = 1) -> [Int]? {
            InsightsService.risingRun(records, thisMonth: 2026 * 12 + 11, firstMonth: 2026 * 12 + first - 1)?.map(\.month)
        }
        let rising = [record(8, 10), record(9, 20), record(10, 30), record(11, 40)]
        #expect(run(rising) == [8, 9, 10, 11])
        // December has only begun: it neither breaks the run nor joins it.
        #expect(run(rising + [record(12, 5)]) == [8, 9, 10, 11])
        #expect(run(rising + [record(12, 50)]) == [8, 9, 10, 11, 12])
        // A month without the category is a gap, not a step.
        #expect(run([record(4, 10), record(6, 20), record(8, 30), record(11, 40)]) == nil)
        // The first month was recorded from its middle.
        #expect(run(rising, first: 9) == nil)
    }

    @Test("Savings topped up every month are not idle")
    func toppedUpAccountIsNotIdle() {
        let old = Self.calendar.date(byAdding: .day, value: -90, to: Date())!
        let recent = Self.calendar.date(byAdding: .day, value: -5, to: Date())!
        let opened = Self.tx(old, 10_000, "Salary", type: .income, account: "savings")
        let topUp = Self.tx(recent, 20_000, "Transfer", type: .internalTransfer, account: "a", to: "savings")
        let accounts = ["a": 100_000.0, "savings": 200_000.0]
        let daily = Self.tx(recent, 1_000, "Food")
        #expect(cards([opened, daily], series: [], accounts: accounts)[.accountDormancy] != nil)
        #expect(cards([opened, daily, topUp], series: [], accounts: accounts)[.accountDormancy] == nil)
    }

    // MARK: - Health

    @Test("The score is the same all month long")
    func scoreHoldsAllMonth() {
        // Full months only: this month's income, or its absence, changes nothing.
        let rows = Self.steadyLife(months: 5)
        let paid = rows + [Self.tx(Date(), 900_000, "Salary", type: .income)]
        #expect(score(rows) == score(paid))
        #expect(score(rows) != nil)
    }

    private func score(_ transactions: [Transaction]) -> Int? {
        let service = makeService()
        let points = service.computePeriodDataPoints(transactions: transactions, granularity: .month, baseCurrency: "KZT")
        let window = InsightsService.healthWindow(points, firstRecord: InsightsService.firstRecordDate(in: transactions))
        #expect(window.count == 5)
        return service.computeHealthScore(
            totalIncome: window.reduce(0) { $0 + $1.income },
            totalExpenses: window.reduce(0) { $0 + $1.expenses },
            latestNetFlow: window.last?.netFlow ?? 0,
            monthsInWindow: window.count,
            baseCurrency: "KZT",
            balanceFor: { _ in 300_000 },
            allTransactions: transactions,
            categories: Self.categories,
            recurringSeries: [Self.rent],
            accounts: [Account(id: "a", name: "Card", currency: "KZT", initialBalance: 0, balance: 0)]
        ).score
    }

    // MARK: - Hidden amounts

    @Test("Hidden amounts are covered inside the advice too, the longer one first")
    func adviceHidesAmounts() {
        var model = InsightFormulaModel(
            id: "x", titleKey: "", icon: "", color: AppColors.accent, heroValueText: "", heroLabelKey: "",
            formulaHeaderKey: "", formulaRows: [], explainerKey: "",
            recommendation: "514 000 ₸ short, 14 000 ₸ a month", baseCurrency: "KZT"
        )
        model.recommendationAmounts = ["14 000 ₸", "514 000 ₸"]
        let hidden = model.recommendation(amountsHidden: true)
        #expect(!hidden.contains("000"))
        #expect(hidden.contains("short"))
        #expect(model.recommendation(amountsHidden: false) == model.recommendation)
    }
}
