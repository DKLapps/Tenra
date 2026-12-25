//
//  UpcomingPaymentsPlanTests.swift
//  TenraTests
//
//  "Upcoming payments": how far the list looks, which payments are on it, their captions and
//  where a tap leads. The payments themselves are forecast_balance's (AgentForecastTests). All
//  amounts are KZT, so no FX state is involved.
//

import Foundation
import Testing
@testable import Tenra

@MainActor
struct UpcomingPaymentsPlanTests {

    private let calendar = FastDateParser.calendar

    private func day(_ key: String) -> Date { FastDateParser.date(from: key)! }

    private static func makeStore() -> TransactionStore {
        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let recurring = RecurringStore(repository: repo)
        let store = TransactionStore(
            repository: repo,
            balanceCoordinator: BalanceCoordinator(repository: repo),
            recurringStore: recurring
        )
        store.categories = [
            CustomCategory(id: "cat_subs", name: "Подписки", colorHex: "#FF2D55", type: .expense),
            CustomCategory(id: "cat_home", name: "Ремонт", colorHex: "#8E8E93", type: .expense),
        ]
        store.accounts = [
            Account(id: "acc_kaspi", name: "Kaspi Gold", currency: "KZT", balance: 300_000),
            Account(id: "acc_hidden", name: "Заначка", currency: "KZT", balance: 100_000, includeInBalance: false),
            Account(
                id: "loan_car", name: "Car loan", currency: "KZT",
                loanInfo: LoanInfo(
                    bankName: "Halyk", loanType: .installment,
                    originalPrincipal: 480_000, remainingPrincipal: 350_000,
                    interestRateAnnual: 0, termMonths: 48,
                    startDate: "2025-09-01", paymentDay: 25, paymentsMade: 13
                ),
                initialBalance: 350_000
            ),
        ]
        recurring.load(series: [
            RecurringSeries(
                id: "rec_netflix", amount: 5_000, currency: "KZT", category: "Подписки", description: "Netflix",
                accountId: "acc_kaspi", frequency: .monthly, startDate: "2026-09-20", kind: .subscription, status: .active
            ),
            // Paid from an account left out of the balance: due all the same.
            RecurringSeries(
                id: "rec_cleaning", amount: 7_000, currency: "KZT", category: "Ремонт", description: "Уборка",
                accountId: "acc_hidden", frequency: .monthly, startDate: "2026-09-22"
            ),
        ], occurrences: [])
        store.transactions = [
            Transaction(id: "t_planned", date: "2026-10-28", description: "Краска", amount: 20_000, currency: "KZT", type: .expense, category: "Ремонт", accountId: "acc_kaspi"),
            Transaction(id: "t_november", date: "2026-11-03", description: "Плитка", amount: 90_000, currency: "KZT", type: .expense, category: "Ремонт", accountId: "acc_kaspi"),
        ]
        return store
    }

    @Test("The list runs to the month's end, or a week when the month ends sooner")
    func horizon() throws {
        let middle = try #require(UpcomingPaymentsPlan.horizon(today: day("2026-10-15"), calendar: calendar))
        #expect(FastDateParser.string(from: middle.until) == "2026-11-01")
        #expect(middle.isMonthEnd)
        // The 25th to the 31st are seven days: still the month.
        let lastWeek = try #require(UpcomingPaymentsPlan.horizon(today: day("2026-10-25"), calendar: calendar))
        #expect(FastDateParser.string(from: lastWeek.until) == "2026-11-01")
        #expect(lastWeek.isMonthEnd)
        let end = try #require(UpcomingPaymentsPlan.horizon(today: day("2026-10-30"), calendar: calendar))
        #expect(FastDateParser.string(from: end.until) == "2026-11-06")
        #expect(!end.isMonthEnd)
    }

    @Test("Subscriptions, recurring payments, loans and planned expenses, by date, with a total")
    func everyPayment() async throws {
        let store = Self.makeStore()
        let plan = try #require(await UpcomingPaymentsPlan.value(store: store, now: day("2026-10-15").addingTimeInterval(12 * 3600)))
        #expect(plan.items.map(\.payment.title) == ["Netflix", "Уборка", "Car loan", "Краска"])
        #expect(plan.items.map { FastDateParser.string(from: $0.payment.date) } == ["2026-10-20", "2026-10-22", "2026-10-25", "2026-10-28"])
        #expect(plan.items.map(\.target) == [
            .subscription("rec_netflix"), .category("cat_home"), .loan("loan_car"), .category("cat_home"),
        ])
        #expect(plan.items.first?.payment.caption?.hasSuffix("Kaspi Gold") == true)
        #expect(plan.items.reduce(0) { $0 + $1.payment.amount } == plan.total)
        #expect(Set(plan.items.map(\.id)).count == plan.items.count)
        #expect(plan.missingRates.isEmpty)
    }

    @Test("A loan's payment says its number, none past the term")
    func loanCaption() throws {
        let caption = try #require(UpcomingPaymentsPlan.loanCaption(paymentsMade: 13, of: 48))
        #expect(caption.contains("14"))
        #expect(caption.contains("48"))
        #expect(UpcomingPaymentsPlan.loanCaption(paymentsMade: 48, of: 48) == nil)
    }

    @Test("Nothing due is an empty list, not a missing one")
    func nothingDue() async throws {
        let store = Self.makeStore()
        store.accounts = store.accounts.filter { !$0.isLoan }
        store.transactions = []
        // The 23rd: both series were charged, the next charges are in November.
        let plan = try #require(await UpcomingPaymentsPlan.value(store: store, now: day("2026-10-23")))
        #expect(plan.items.isEmpty)
        #expect(plan.total == 0)
    }
}
