//
//  AnalyticsScreenTests.swift
//  TenraTests
//
//  The figures of the Analytics screen on one worked example (docs/archive/plans/2026-12-30-analytics-screen.md):
//  16 December 2026, a salary of 500 000 ₸ on the 5th, rent of 150 000 ₸ on the 1st, 4 000 ₸ of food
//  a day since 1 August, and cafés of 1 000 ₸ a day until December, 3 000 ₸ a day in it.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.serialized, .sharedProcessState)
struct AnalyticsScreenTests {

    init() {
        CurrencyRateStore.shared.clearAll()
    }

    private static let calendar = Calendar.current
    private static let now = date("2026-12-16")
    private static let categories = [
        CustomCategory(id: "food", name: "Food", colorHex: "#22c55e", type: .expense),
        CustomCategory(id: "cafe", name: "Cafe", colorHex: "#f97316", type: .expense),
        CustomCategory(id: "home", name: "Home", colorHex: "#a855f7", type: .expense),
        CustomCategory(id: "salary", name: "Salary", colorHex: "#3b82f6", type: .income),
    ]
    private static let series = [
        repeating("rent", 150_000, "Home", start: "2026-08-01"),
        repeating("salary", 500_000, "Salary", start: "2026-08-05"),
    ]

    private static func date(_ text: String) -> Date { FastDateParser.date(from: text)! }

    private static func repeating(_ id: String, _ amount: Decimal, _ category: String, start: String) -> RecurringSeries {
        RecurringSeries(
            id: id, amount: amount, currency: "KZT", category: category,
            description: id, frequency: .monthly, startDate: start, lastGeneratedDate: nil
        )
    }

    private static func tx(
        _ day: String, _ amount: Double, _ category: String, type: TransactionType = .expense, series: String? = nil
    ) -> Transaction {
        Transaction(
            id: "\(day)-\(category)-\(amount)", date: day, description: category, amount: amount,
            currency: "KZT", type: type, category: category, accountId: "a", recurringSeriesId: series
        )
    }

    private static func life(from start: String = "2026-08-01") -> [Transaction] {
        var day = date(start)
        var rows: [Transaction] = []
        while day <= now {
            let text = FastDateParser.string(from: day)
            rows.append(tx(text, 4_000, "Food"))
            rows.append(tx(text, text >= "2026-12-01" ? 3_000 : 1_000, "Cafe"))
            switch calendar.component(.day, from: day) {
            case 1: rows.append(tx(text, 150_000, "Home", series: "rent"))
            case 5: rows.append(tx(text, 500_000, "Salary", type: .income, series: "salary"))
            default: break
            }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return rows
    }

    private func overview(
        _ granularity: InsightGranularity = .month, _ rows: [Transaction]? = nil, projection: MonthProjection? = nil
    ) throws -> PeriodOverview {
        let rows = rows ?? Self.life()
        return try #require(PeriodOverview.build(
            granularity: granularity, transactions: rows, firstRecord: InsightsService.firstRecordDate(in: rows),
            baseCurrency: "KZT", rates: RateSnapshot(), projection: projection, now: Self.now
        ))
    }

    // MARK: - The chart

    @Test("The month stands against the same day of the last one")
    func monthByDays() throws {
        let month = try overview()
        #expect(month.today == 16)
        #expect(month.length == 31)
        // 150 000 of rent, 7 000 a day against 5 000.
        #expect(month.now.expenses == 150_000 + 16 * 7_000)
        #expect(month.previousToday?.expenses == 230_000)
        #expect(month.now.net == 500_000 - 262_000)
        #expect(month.previous.count == 31)
        // November has 30 days: the 31st stands against the whole of it.
        #expect(month.previous.last?.expenses == 300_000)
        #expect(month.previousByCategory["Cafe"] == 16_000)
        #expect(month.previousByCategory["Home"] == 150_000)
        #expect(month.recordedDays == 138)
    }

    @Test("A week, a quarter and a year follow their own days; all time has none")
    func otherPeriods() throws {
        let week = try overview(.week)
        #expect(week.length == 7)
        #expect(week.now.expenses == Double(week.today) * 7_000)
        #expect(week.previousToday?.expenses == Double(week.today) * 7_000)
        let quarter = try overview(.quarter)
        #expect(quarter.length == 92)
        // August to September is not the whole of the quarter before.
        #expect(!quarter.isComparable)
        #expect(try overview(.year).previousToday == nil)
        #expect(PeriodOverview.build(
            granularity: .allTime, transactions: Self.life(), firstRecord: Self.now, baseCurrency: "KZT",
            rates: RateSnapshot(), projection: nil, now: Self.now
        ) == nil)
    }

    @Test("Without a full month before it nothing is compared")
    func firstMonth() throws {
        let month = try overview(.month, Self.life(from: "2026-11-10"))
        #expect(!month.isComparable)
        #expect(month.previousByCategory.isEmpty)
        #expect(month.reading(day: 3, side: .expenses).previous == nil)
    }

    @Test("The projected end is the month's forecast; a day ahead lies on the way to it")
    func projectedEnd() throws {
        let projection = try #require(InsightsService.monthProjection(
            transactions: Self.life(), recurringSeries: Self.series, categories: Self.categories, accounts: [],
            baseCurrency: "KZT", rates: RateSnapshot(), spentSoFar: 262_000, now: Self.now
        ))
        #expect(projection.daysLeft == 15)
        #expect(projection.planned == 0)
        // The next salary is in January.
        #expect(projection.incomeToCome == 0)
        let month = try overview(projection: projection)
        #expect(month.projectedEnd(.expenses) == projection.expenses)
        #expect(month.projectedEnd(.income) == nil)
        let halfway = month.reading(day: 31, side: .expenses)
        #expect(halfway.isProjected)
        #expect(halfway.value == projection.expenses)
        #expect(month.reading(day: 10, side: .expenses).value == 220_000)
        #expect(month.reading(day: 10, side: .expenses).previous == 200_000)
        // No forecast in the first two weeks of recording.
        #expect(try overview(.month, Self.life(from: "2026-12-05"), projection: projection).projected == nil)
    }

    @Test("Before payday the salary is still to come")
    func incomeToCome() throws {
        let income = InsightsService.plannedIncome(
            transactions: [Self.tx("2026-12-20", 30_000, "Gift", type: .income)], recurringSeries: Self.series,
            categories: Self.categories, baseCurrency: "KZT", rates: RateSnapshot(),
            after: Self.date("2026-12-03"), before: Self.date("2027-01-01")
        )
        #expect(income == 530_000)
    }

    // MARK: - Above usual

    @Test("A category is above usual against the same days, not against whole months")
    func aboveUsual() throws {
        func rises(_ rows: [Transaction]) -> [InsightsService.CategoryRise] {
            InsightsService.categoriesAboveUsual(
                transactions: rows, baseCurrency: "KZT", rates: RateSnapshot(),
                firstRecord: InsightsService.firstRecordDate(in: rows), now: Self.now
            )
        }
        let rise = try #require(rises(Self.life()).first)
        #expect(rises(Self.life()).count == 1)
        #expect(rise.key == "Cafe")
        #expect(rise.spent == 48_000)
        #expect(rise.lastMonth == 16_000)
        #expect(abs(rise.usual - 16_000) < 0.01)
        // One sofa is a purchase, not a habit.
        #expect(!rises(Self.life() + [Self.tx("2026-12-10", 300_000, "Food")]).contains { $0.key == "Food" })
        // Three full months first.
        #expect(rises(Self.life(from: "2026-09-10")).isEmpty)
    }

    // MARK: - Worth a look

    private static func insight(_ type: InsightType, _ now: Double, subject: InsightSubject?, name: String = "", detail: InsightDetailData? = nil) -> Insight {
        Insight(
            id: "\(type)", type: type, title: "", subtitle: name,
            metric: InsightMetric(value: now, formattedValue: "", currency: "KZT", unit: nil),
            trend: nil, severity: .warning, category: .spending, detailData: detail, subject: subject
        )
    }

    @Test("At most three things, the most pressing first, each named once")
    func attention() {
        let found = AttentionItem.items(
            from: [
                Self.insight(.averageCheckGrowth, 9_000, subject: .init(key: "magnum", before: 7_000), name: "Magnum"),
                Self.insight(.categoryTrend, 48_000, subject: .init(key: "Cafe", before: 20_000)),
                Self.insight(.subscriptionPriceIncrease, 7_000, subject: .init(key: "music", before: 6_000, perYear: 12_000), name: "Music"),
                Self.insight(.spendingSpike, 48_000, subject: .init(key: "Cafe", before: 30_000)),
                Self.insight(.spendingForecast, 1, subject: nil),
            ],
            categories: Self.categories, series: [], baseCurrency: "KZT"
        )
        #expect(found.map(\.kind) == [.aboveUsual, .priceUp, .checkUp])
        #expect(found.map(\.subject) == ["Cafe", "music", "magnum"])
        let money: (Double, String) -> String = { amount, _ in String(Int(amount)) }
        // The words are the language's; the figures are the same in each.
        #expect(found[0].title(money).contains("18000"))
        #expect(found[0].text(money).contains("48000"))
        #expect(found[0].text(money).contains("30000"))
        #expect(found[1].text(money).contains("12000"))
    }

    @Test("The advice names what would raise the score most")
    func healthRaise() {
        func score(savings: Int, budgets: Int, cushion: Int, recurring: Int = 100, recurringPercent: Double = 10) -> FinancialHealthScore {
            FinancialHealthScore(
                score: 70, grade: "", gradeColor: AppColors.accent,
                savingsRateScore: savings, budgetAdherenceScore: budgets, recurringRatioScore: recurring,
                emergencyFundScore: cushion, cashflowScore: 100,
                savingsRatePercent: 14, budgetsOnTrack: 3, budgetsTotal: 4, recurringMonthlyTotal: 0,
                recurringPercentOfIncome: recurringPercent, monthsCovered: 2, avgMonthlyExpenses: 1, avgMonthlyNetFlow: 1,
                totalBalance: 1, netFlowPercent: 1, totalIncomeWindow: 1, totalExpensesWindow: 1, baseCurrency: "KZT",
                isBudgetComponentActive: true, monthsInWindow: 3
            )
        }
        #expect(HealthRaise.part(of: score(savings: 70, budgets: 90, cushion: 80)) == .savings)
        #expect(HealthRaise.part(of: score(savings: 100, budgets: 50, cushion: 70)) == .budgets)
        #expect(HealthRaise.part(of: score(savings: 100, budgets: 100, cushion: 60)) == .cushion)
        #expect(HealthRaise.part(of: score(savings: 100, budgets: 100, cushion: 100)) == nil)
        // A share of regular payments anyone lives with is no advice.
        #expect(HealthRaise.part(of: score(savings: 100, budgets: 100, cushion: 100, recurring: 60, recurringPercent: 25)) == nil)
    }
}

// MARK: - "It's fine" and the buttons

@MainActor
struct AttentionDismissalsTests {

    private let defaults = UserDefaults(suiteName: "attention-\(UUID().uuidString)")!
    private static let today = FastDateParser.date(from: "2026-12-16")!

    private func item(_ kind: AttentionItem.Kind, now: Double, before: Double = 1, period: String? = nil) -> AttentionItem {
        AttentionItem(
            kind: kind, subject: "Cafe", name: "Cafe", icon: nil, tint: nil, now: now, before: before, currency: "KZT",
            periodStart: period.flatMap(FastDateParser.date),
            insight: Insight(
                id: "x", type: .spendingSpike, title: "", subtitle: "",
                metric: InsightMetric(value: now, formattedValue: "", currency: "KZT", unit: nil),
                trend: nil, severity: .warning, category: .spending, detailData: nil
            )
        )
    }

    @Test("A limit and a month above usual come back in their next period only")
    func nextPeriod() {
        let answers = AttentionDismissals(defaults: defaults)
        for kind in [AttentionItem.Kind.overLimit, .limitAtRisk, .aboveUsual] {
            answers.dismiss(item(kind, now: 100, period: "2026-12-01"), now: Self.today)
            // It grows on: the same reason.
            #expect(answers.hides(item(kind, now: 300, period: "2026-12-01")))
            #expect(!answers.hides(item(kind, now: 100, period: "2027-01-01")))
        }
        // One answer is about one thing: a limit at risk that is passed is another.
        #expect(!AttentionDismissals(defaults: UserDefaults(suiteName: UUID().uuidString)!).hides(item(.overLimit, now: 1)))
    }

    @Test("A price comes back when it rises again, a habit when it grows by a tenth")
    func grew() {
        let answers = AttentionDismissals(defaults: defaults)
        answers.dismiss(item(.priceUp, now: 7_000), now: Self.today)
        #expect(answers.hides(item(.priceUp, now: 7_000)))
        #expect(!answers.hides(item(.priceUp, now: 8_000)))
        answers.dismiss(item(.rising, now: 40_000), now: Self.today)
        #expect(answers.hides(item(.rising, now: 42_000)))
        #expect(!answers.hides(item(.rising, now: 44_000)))
    }

    @Test("The answer outlives a restart and goes with the data")
    func kept() {
        let card = item(.priceUp, now: 7_000)
        AttentionDismissals(defaults: defaults).dismiss(card, now: Self.today)
        let answers = AttentionDismissals(defaults: defaults)
        #expect(answers.hides(card))
        answers.clear()
        #expect(!answers.hides(card))
        #expect(!AttentionDismissals(defaults: defaults).hides(card))
    }

    @Test("An answered card makes room for the next one, and its push stays quiet")
    func makesRoom() {
        let categories = [
            CustomCategory(id: "cafe", name: "Cafe", colorHex: "#f97316", type: .expense),
            CustomCategory(id: "food", name: "Food", colorHex: "#22c55e", type: .expense, budgetAmount: 90_000),
        ]
        func insight(_ type: InsightType, _ key: String) -> Insight {
            Insight(
                id: "\(type)", type: type, title: "", subtitle: key,
                metric: InsightMetric(value: 48_000, formattedValue: "", currency: "KZT", unit: nil),
                trend: nil, severity: .warning, category: .spending, detailData: nil,
                subject: InsightSubject(key: key, before: 30_000)
            )
        }
        let insights = [insight(.spendingSpike, "Cafe"), insight(.categoryTrend, "Food")]
        let answers = AttentionDismissals(defaults: defaults)
        func shown() -> [AttentionItem] {
            AttentionItem.items(from: insights, categories: categories, series: [], baseCurrency: "KZT", limit: 1, now: Self.today, isHidden: answers.hides)
        }
        #expect(shown().map(\.action) == [.setLimit(categoryId: "cafe")])
        answers.dismiss(shown()[0], now: Self.today)
        #expect(shown().map(\.action) == [.changeLimit(categoryId: "food")])
    }

    @Test("The limit starts from an ordinary month, rounded up")
    func suggestedLimit() {
        func row(_ day: String, _ amount: Double) -> Transaction {
            Transaction(id: day, date: day, description: "", amount: amount, currency: "KZT", type: .expense, category: "Cafe", accountId: "a")
        }
        let limit = AttentionItem.suggestedLimit(
            forCategory: "Cafe",
            transactions: [row("2026-09-10", 40_000), row("2026-10-10", 50_100), row("2026-11-10", 51_800), row("2026-12-10", 900_000)],
            baseCurrency: "KZT", rates: RateSnapshot(), now: Self.today
        )
        #expect(limit == 48_000)
        #expect(AttentionItem.suggestedLimit(
            forCategory: "Taxi", transactions: [], baseCurrency: "KZT", rates: RateSnapshot(), now: Self.today
        ) == nil)
    }
}
